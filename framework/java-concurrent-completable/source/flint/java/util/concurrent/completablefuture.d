// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/CompletableFuture.java
/*
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

/*
 * This file is available under and governed by the GNU General Public
 * License version 2 only, as published by the Free Software Foundation.
 * However, the following notice accompanied the original version of this
 * file:
 *
 * Written by Doug Lea with assistance from members of JCP JSR-166
 * Expert Group and released to the public domain, as explained at
 * http://creativecommons.org/publicdomain/zero/1.0/
 */
// Modified by the Flint authors: the result and the completion stack are `flint.conc` process slots instead of
// VarHandles; the completion engine is the non-template `ErasedCompletableFuture` (Java's CompletableFuture<?>),
// whose completions carry erased delegates that the typed `CompletableFuture!T` builds from Java's functional
// interfaces or D delegates (D-JDK-17); a non-class result is boxed; the delay scheduler is one daemon thread over a
// park-lock condition instead of a ScheduledThreadPoolExecutor.
/++
Java's `CompletableFuture`: a `Future` that may be completed explicitly, and a `CompletionStage` whose dependent
functions run when it completes.

`ErasedCompletableFuture` holds the result-independent engine: the result slot (a value, or an `AltResult` holding
null or the exception), the Treiber stack of dependent completions, `postComplete`, the waiting `get` and `join`,
and every completion kind. `CompletableFuture!T` is the typed facade; each `thenApply`-style method takes a Java
functional interface or a D delegate. Java's wildcard `CompletableFuture<?>` is `ErasedCompletableFuture`
(D-JDK-17). The default asynchronous executor is the common `ForkJoinPool` when its parallelism is above one, and
otherwise a new thread per task, as in Java.
+/
module flint.java.util.concurrent.completablefuture;

import flint.conc.parklock : monotonicNow;
import flint.conc.slot : ProcessSlot;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtimeexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.completionexception : CompletionException;
import flint.java.util.concurrent.completionstage : CompletionStage;
import flint.java.util.concurrent.executionexception : ExecutionException;
import flint.java.util.concurrent.executor : Executor;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjointask : ForkJoinTask;
import flint.java.util.concurrent.future : Future, FutureState;
import flint.java.util.concurrent.internal.delayscheduler : DelayedTask, delay;
import flint.java.util.concurrent.locks.internal.parking : parkCurrent, unparkThread;
import flint.jdk.java.util.concurrent.timeoutexception : TimeoutException;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.function_.function_ : Function;
import flint.java.util.function_.supplier : Supplier;
import flint.java.util.function_ : BiConsumer, BiFunction;

@safe:

// tryFire modes.
private enum int SYNC = 0;
private enum int ASYNC = 1;
private enum int NESTED = -1;

/// Java's `CompletableFuture.AsynchronousCompletionTask`: marks the tasks `*Async` methods submit.
interface AsynchronousCompletionTask
{
}

// The result of a future that completed with null or exceptionally; null `ex` means a null value.
private final class AltResult
{
    Throwable ex;

    this(Throwable ex) pure nothrow @nogc
    {
        this.ex = ex;
    }
}

private shared ProcessSlot!AltResult nilSlot;
private shared ProcessSlot!Executor asyncPoolSlot;

// The shared null result (Java's NIL).
private AltResult nil() nothrow
{
    auto existing = nilSlot.get();
    return existing !is null ? existing : nilSlot.setIfAbsent(new AltResult(null));
}

// A non-class result value.
private final class Box(T)
{
    T value;

    this(T value)
    {
        this.value = value;
    }
}

/// A `T` as the engine stores it: a class reference as itself, anything else boxed.
package(flint.java) Object encodeValue(T)(T value)
{
    static if (is(T == class) || is(T == interface))
        return cast(Object) value;
    else
        return new Box!T(value);
}

/// The `T` a stored value holds; null (Java's null result) gives `T.init`.
package(flint.java) T decodeValue(T)(Object r)
{
    static if (is(T == class) || is(T == interface))
        return cast(T) r;
    else
    {
        auto b = cast(Box!T) r;
        return b is null ? T.init : b.value;
    }
}

private AltResult encodeThrowable(Throwable x)
{
    return new AltResult(cast(CompletionException) x !is null ? x : new CompletionException(x));
}

private Object encodeThrowable(Throwable x, Object r)
{
    if (cast(CompletionException) x is null)
        x = new CompletionException(x);
    else if (auto alt = cast(AltResult) r)
    {
        if (x is alt.ex)
            return r;
    }
    return new AltResult(x);
}

private Object encodeRelay(Object r)
{
    if (auto alt = cast(AltResult) r)
    {
        if (alt.ex !is null && cast(CompletionException) alt.ex is null)
            return new AltResult(new CompletionException(alt.ex));
    }
    return r;
}

// The exception an AltResult holds, or null for a value or the null result.
private Throwable exceptionOf(Object r) nothrow @nogc
{
    auto alt = cast(AltResult) r;
    return alt is null ? null : alt.ex;
}

// The value a result holds: null for the null result.
private Object valueOf(Object r) nothrow @nogc
{
    return cast(AltResult) r !is null ? null : r;
}

/// Java's `CompletableFuture<?>`: the result-independent engine of every `CompletableFuture!T`.
abstract class ErasedCompletableFuture
{
    private shared ProcessSlot!Object result_;
    private shared ProcessSlot!Completion stack_;

    /// An incomplete future.
    this() pure nothrow @nogc
    {
    }

    // A future completed with the encoded result `r`.
    protected this(Object r) nothrow @nogc
    {
        result_.set(r);
    }

    package(flint.java) final Object result() nothrow @nogc
    {
        return result_.get();
    }

    package(flint.java) final bool internalComplete(Object r) nothrow @nogc
    {
        return result_.compareAndSet(null, r);
    }

    package(flint.java) final bool completeValueObject(Object v) nothrow
    {
        return result_.compareAndSet(null, v is null ? nil() : v);
    }

    package(flint.java) final bool completeNull() nothrow
    {
        return result_.compareAndSet(null, nil());
    }

    package(flint.java) final bool completeThrowable(Throwable x)
    {
        return result_.compareAndSet(null, encodeThrowable(x));
    }

    package(flint.java) final bool completeThrowable(Throwable x, Object r)
    {
        return result_.compareAndSet(null, encodeThrowable(x, r));
    }

    package(flint.java) final bool completeRelay(Object r)
    {
        return result_.compareAndSet(null, encodeRelay(r));
    }

    private bool tryPushStack(Completion c) nothrow @nogc
    {
        auto h = stack_.get();
        c.next.set(h);
        return stack_.compareAndSet(h, c);
    }

    private void pushStack(Completion c) nothrow @nogc
    {
        while (!tryPushStack(c))
        {
        }
    }

    /// Pop and fire every dependent; nested completions are pushed back instead of recursing.
    package(flint.java) final void postComplete()
    {
        ErasedCompletableFuture f = this;
        Completion h;
        for (;;)
        {
            h = f.stack_.get();
            if (h is null)
            {
                if (f is this)
                    break;
                f = this;
                h = f.stack_.get();
                if (h is null)
                    break;
            }
            auto t = h.next.get();
            if (f.stack_.compareAndSet(h, t))
            {
                if (t !is null)
                {
                    if (f !is this)
                    {
                        pushStack(h);
                        continue;
                    }
                    h.next.compareAndSet(t, null);
                }
                auto d = h.tryFire(NESTED);
                f = d is null ? this : d;
            }
        }
    }

    // Unlink dead completions from the stack.
    package(flint.java) final void cleanStack() nothrow
    {
        auto p = stack_.get();
        for (bool unlinked = false;;)
        {
            if (p is null)
                return;
            if (p.isLive())
            {
                if (unlinked)
                    return;
                break;
            }
            auto next = p.next.get();
            if (stack_.compareAndSet(p, next))
            {
                unlinked = true;
                p = next;
            }
            else
                p = stack_.get();
        }
        for (auto q = p.next.get(); q !is null;)
        {
            auto s = q.next.get();
            if (q.isLive())
            {
                p = q;
                q = s;
            }
            else if (p.next.compareAndSet(q, s))
                break;
            else
                q = p.next.get();
        }
    }

    // Push `c` unless done; fire it if done.
    package(flint.java) final void unipush(Completion c)
    {
        if (c is null)
            return;
        while (!tryPushStack(c))
        {
            if (result() !is null)
            {
                c.next.set(null);
                break;
            }
        }
        if (result() !is null)
            c.tryFire(SYNC);
    }

    // After firing a dependent: clean or complete the source, and complete this one or hand it to the caller.
    package(flint.java) final ErasedCompletableFuture postFire(ErasedCompletableFuture a, int mode)
    {
        if (a !is null && a.stack_.get() !is null)
        {
            auto r = a.result();
            if (r is null)
                a.cleanStack();
            if (mode >= 0 && (r !is null || a.result() !is null))
                a.postComplete();
        }
        if (result() !is null && stack_.get() !is null)
        {
            if (mode < 0)
                return this;
            postComplete();
        }
        return null;
    }

    package(flint.java) final ErasedCompletableFuture postFire(ErasedCompletableFuture a,
            ErasedCompletableFuture b, int mode)
    {
        if (b !is null && b.stack_.get() !is null)
        {
            auto r = b.result();
            if (r is null)
                b.cleanStack();
            if (mode >= 0 && (r !is null || b.result() !is null))
                b.postComplete();
        }
        return postFire(a, mode);
    }

    // Push a two-input completion on this and on `b`.
    package(flint.java) final void bipush(ErasedCompletableFuture b, BiCompletion c)
    {
        if (c is null)
            return;
        while (result() is null)
        {
            if (tryPushStack(c))
            {
                if (b.result() is null)
                    b.unipush(new CoCompletion(c));
                else if (result() !is null)
                    c.tryFire(SYNC);
                return;
            }
        }
        b.unipush(c);
    }

    // Push an either-input completion on this and on `b`.
    package(flint.java) final void orpush(ErasedCompletableFuture b, BiCompletion c)
    {
        if (c is null)
            return;
        while (!tryPushStack(c))
        {
            if (result() !is null)
            {
                c.next.set(null);
                break;
            }
        }
        if (result() !is null)
            c.tryFire(SYNC);
        else
            b.unipush(new CoCompletion(c));
    }

    // ---- stages: `d` is the dependent the typed facade created

    package(flint.java) final void uniApplyStage(Executor e, ErasedCompletableFuture d, MapFn f)
    {
        auto r = result();
        if (r is null)
        {
            unipush(new UniApply(e, d, this, f));
            return;
        }
        if (auto x = exceptionOf(r))
        {
            d.result_.set(encodeThrowable(x, r));
            return;
        }
        try
        {
            if (e !is null)
                e.execute(new UniApply(null, d, this, f));
            else
                d.completeValueObject(f(valueOf(r)));
        }
        catch (Exception ex)
            d.result_.set(encodeThrowable(ex));
    }

    package(flint.java) final void uniWhenCompleteStage(Executor e, ErasedCompletableFuture d, WhenFn f)
    {
        auto r = result();
        if (r is null)
            unipush(new UniWhenComplete(e, d, this, f));
        else if (e is null)
            d.uniWhenComplete(r, f, null);
        else
        {
            try
                e.execute(new UniWhenComplete(null, d, this, f));
            catch (Exception ex)
                d.result_.set(encodeThrowable(ex));
        }
    }

    private bool uniWhenComplete(Object r, WhenFn f, UniWhenComplete c)
    {
        if (result() !is null)
            return true;
        Throwable x = null;
        try
        {
            if (c !is null && !c.claim())
                return false;
            x = exceptionOf(r);
            f(valueOf(r), x);
            if (x is null)
            {
                internalComplete(r);
                return true;
            }
        }
        catch (Exception ex)
        {
            if (x is null)
                x = ex;
        }
        completeThrowable(x, r);
        return true;
    }

    package(flint.java) final void uniHandleStage(Executor e, ErasedCompletableFuture d, HandleFn f)
    {
        auto r = result();
        if (r is null)
            unipush(new UniHandle(e, d, this, f));
        else if (e is null)
            d.uniHandle(r, f, null);
        else
        {
            try
                e.execute(new UniHandle(null, d, this, f));
            catch (Exception ex)
                d.result_.set(encodeThrowable(ex));
        }
    }

    private bool uniHandle(Object r, HandleFn f, UniHandle c)
    {
        if (result() is null)
        {
            try
            {
                if (c !is null && !c.claim())
                    return false;
                completeValueObject(f(valueOf(r), exceptionOf(r)));
            }
            catch (Exception ex)
                completeThrowable(ex);
        }
        return true;
    }

    package(flint.java) final void uniExceptionallyStage(Executor e, ErasedCompletableFuture d, RecoverFn f)
    {
        auto r = result();
        if (r is null)
            unipush(new UniExceptionally(e, d, this, f));
        else if (e is null)
            d.uniExceptionally(r, f, null);
        else
        {
            try
                e.execute(new UniExceptionally(null, d, this, f));
            catch (Exception ex)
                d.result_.set(encodeThrowable(ex));
        }
    }

    private bool uniExceptionally(Object r, RecoverFn f, UniExceptionally c)
    {
        if (result() is null)
        {
            try
            {
                if (c !is null && !c.claim())
                    return false;
                if (auto x = exceptionOf(r))
                    completeValueObject(f(x));
                else
                    internalComplete(r);
            }
            catch (Exception ex)
                completeThrowable(ex);
        }
        return true;
    }

    package(flint.java) final void uniComposeStage(Executor e, ErasedCompletableFuture d, ComposeFn f)
    {
        auto r = result();
        if (r is null)
        {
            unipush(new UniCompose(e, d, this, f));
            return;
        }
        if (auto x = exceptionOf(r))
        {
            d.result_.set(encodeThrowable(x, r));
            return;
        }
        try
        {
            if (e !is null)
                e.execute(new UniCompose(null, d, this, f));
            else
                d.relayFrom(f(valueOf(r)), true);
        }
        catch (Exception ex)
            d.result_.set(encodeThrowable(ex));
    }

    package(flint.java) final void uniComposeExceptionallyStage(Executor e, ErasedCompletableFuture d,
            RecoverComposeFn f)
    {
        auto r = result();
        Throwable x;
        if (r is null)
            unipush(new UniComposeExceptionally(e, d, this, f));
        else if ((x = exceptionOf(r)) is null)
            d.internalComplete(r);
        else
        {
            try
            {
                if (e !is null)
                    e.execute(new UniComposeExceptionally(null, d, this, f));
                else
                    d.relayFrom(f(x), true);
            }
            catch (Exception ex)
                d.result_.set(encodeThrowable(ex));
        }
    }

    // Complete this from `g`'s result now, or once `g` completes. `direct` stores the result without a CAS (a
    // dependent nobody else sees yet).
    private void relayFrom(ErasedCompletableFuture g, bool direct)
    {
        if (g is null)
            throw new NullPointerException();
        auto s = g.result();
        if (s !is null)
        {
            if (direct)
                result_.set(encodeRelay(s));
            else
                completeRelay(s);
        }
        else
            g.unipush(new UniRelay(this, g));
    }

    package(flint.java) final void uniCopyStage(ErasedCompletableFuture d)
    {
        auto r = result();
        if (r !is null)
            d.result_.set(encodeRelay(r));
        else
            unipush(new UniRelay(d, this));
    }

    package(flint.java) final void biApplyStage(Executor e, ErasedCompletableFuture b,
            ErasedCompletableFuture d, BiMapFn f)
    {
        if (b is null)
            throw new NullPointerException();
        Object r, s;
        if ((r = result()) is null || (s = b.result()) is null)
            bipush(b, new BiApply(e, d, this, b, f));
        else if (e is null)
            d.biApply(r, s, f, null);
        else
        {
            try
                e.execute(new BiApply(null, d, this, b, f));
            catch (Exception ex)
                d.result_.set(encodeThrowable(ex));
        }
    }

    private bool biApply(Object r, Object s, BiMapFn f, BiApply c)
    {
        if (result() !is null)
            return true;
        if (auto x = exceptionOf(r))
        {
            completeThrowable(x, r);
            return true;
        }
        if (auto x = exceptionOf(s))
        {
            completeThrowable(x, s);
            return true;
        }
        try
        {
            if (c !is null && !c.claim())
                return false;
            completeValueObject(f(valueOf(r), valueOf(s)));
        }
        catch (Exception ex)
            completeThrowable(ex);
        return true;
    }

    package(flint.java) final void orApplyStage(Executor e, ErasedCompletableFuture b,
            ErasedCompletableFuture d, MapFn f)
    {
        if (b is null)
            throw new NullPointerException();
        Object r;
        ErasedCompletableFuture z;
        if ((r = (z = this).result()) !is null || (r = (z = b).result()) !is null)
        {
            z.uniApplyStage(e, d, f);
            return;
        }
        orpush(b, new OrApply(e, d, this, b, f));
    }

    // ---- waiting

    // Wait for the result; null when an interruptible wait was interrupted.
    package(flint.java) final Object waitingGet(bool interruptible)
    {
        if (interruptible && Thread.interrupted())
            return null;
        Signaller q = null;
        bool queued = false;
        Object r;
        while ((r = result()) is null)
        {
            if (q is null)
                q = new Signaller(interruptible, 0, 0);
            else if (!queued)
                queued = tryPushStack(q);
            else if (interruptible && q.interrupted)
            {
                q.thread.set(null);
                cleanStack();
                return null;
            }
            else
            {
                try
                    ForkJoinPool.managedBlock(q);
                catch (InterruptedException)
                    q.interrupted = true;
            }
        }
        if (q !is null)
        {
            q.thread.set(null);
            if (q.interrupted)
                Thread.currentThread().interrupt();
        }
        postComplete();
        return r;
    }

    // Wait at most `nanos`; null when interrupted, TimeoutException when the time passes.
    package(flint.java) final Object timedGet(long nanos)
    {
        const d = monotonicNow() + nanos;
        const deadline = d == 0 ? 1 : d;
        bool interrupted = false, queued = false;
        Signaller q = null;
        Object r = null;
        for (;;)
        {
            if (interrupted || (interrupted = Thread.interrupted()) == true)
                break;
            if ((r = result()) !is null)
                break;
            if (nanos <= 0)
                break;
            if (q is null)
                q = new Signaller(true, nanos, deadline);
            else if (!queued)
                queued = tryPushStack(q);
            else
            {
                try
                {
                    ForkJoinPool.managedBlock(q);
                    interrupted = q.interrupted;
                    nanos = q.nanos;
                }
                catch (InterruptedException)
                    interrupted = true;
            }
        }
        return finishTimedGet(q, r, interrupted);
    }

    // timedGet's ending: retire the signaller, and report the result, an interrupt (null) or the timeout.
    private Object finishTimedGet(Signaller q, Object r, bool interrupted)
    {
        if (q !is null)
        {
            q.thread.set(null);
            if (r is null)
                cleanStack();
        }
        if (r !is null)
        {
            if (interrupted)
                Thread.currentThread().interrupt();
            postComplete();
            return r;
        }
        if (interrupted)
            return null;
        throw new TimeoutException();
    }

    // Java's reportGet: the value, or the exception `get` throws.
    package(flint.java) static Object reportGet(Object r)
    {
        if (r is null)
            throw new InterruptedException();
        if (auto alt = cast(AltResult) r)
        {
            Throwable x = alt.ex, cause;
            if (x is null)
                return null;
            if (auto c = cast(CancellationException) x)
                throw c;
            if (cast(CompletionException) x !is null && (cause = causeOf(x)) !is null)
                x = cause;
            throw new ExecutionException(x);
        }
        return r;
    }

    // Java's reportJoin: the value, or the unchecked exception `join` throws.
    package(flint.java) static Object reportJoin(Object r)
    {
        if (auto alt = cast(AltResult) r)
        {
            Throwable x = alt.ex;
            if (x is null)
                return null;
            if (auto c = cast(CancellationException) x)
                throw c;
            if (auto c = cast(CompletionException) x)
                throw c;
            throw new CompletionException(x);
        }
        return r;
    }

    // ---- result-independent public API

    /// Whether the future completed in any way.
    bool isDone()
    {
        return result() !is null;
    }

    /// Complete with `ex` if not already done; whether this call completed it.
    bool completeExceptionally(Throwable ex)
    {
        if (ex is null)
            throw new NullPointerException();
        const triggered = internalComplete(new AltResult(ex));
        postComplete();
        return triggered;
    }

    /// Complete with a `CancellationException` if not already done; whether the future is now cancelled.
    bool cancel(bool mayInterruptIfRunning)
    {
        const cancelled = result() is null && internalComplete(new AltResult(new CancellationException()));
        postComplete();
        return cancelled || isCancelled();
    }

    /// Whether the future was cancelled before it completed normally.
    bool isCancelled()
    {
        return cast(CancellationException) exceptionOf(result()) !is null;
    }

    /// Whether the future completed exceptionally, cancellation included.
    bool isCompletedExceptionally()
    {
        return exceptionOf(result()) !is null;
    }

    /// The future's `Future.State`.
    FutureState state()
    {
        auto r = result();
        if (r is null)
            return FutureState.RUNNING;
        auto x = exceptionOf(r);
        if (x is null)
            return FutureState.SUCCESS;
        return cast(CancellationException) x !is null ? FutureState.CANCELLED : FutureState.FAILED;
    }

    /// The exception of a future that completed exceptionally (not by cancellation); `IllegalStateException`
    /// otherwise. A `CompletionException` with a cause is unwrapped.
    Throwable exceptionNow()
    {
        auto x = exceptionOf(result());
        if (x !is null && cast(CancellationException) x is null)
        {
            if (cast(CompletionException) x !is null)
            {
                if (auto cause = causeOf(x))
                    x = cause;
            }
            return x;
        }
        throw new IllegalStateException();
    }

    /// Force the exceptional result, whether or not the future is done.
    void obtrudeException(Throwable ex)
    {
        if (ex is null)
            throw new NullPointerException();
        result_.set(new AltResult(ex));
        postComplete();
    }

    /// An estimate of the dependents waiting for this future.
    int getNumberOfDependents()
    {
        int count = 0;
        for (auto p = stack_.get(); p !is null; p = p.next.get())
            ++count;
        return count;
    }

    /// The completion state, as Java's `toString` reports it after the identity.
    override string toString()
    {
        import flint.java.lang.runtimeexception : javaToString;

        auto r = result();
        const count = getNumberOfDependents();
        string state;
        if (r is null)
            state = count == 0 ? "[Not completed]" : "[Not completed, " ~ decimal(count) ~ " dependents]";
        else if (auto x = exceptionOf(r))
            state = "[Completed exceptionally: " ~ javaToString(x) ~ "]";
        else
            state = "[Completed normally]";
        return "java.util.concurrent.CompletableFuture" ~ state;
    }

    /// The executor of `*Async` methods without one. Java's `defaultExecutor`.
    Executor defaultExecutor()
    {
        return asyncPool();
    }

    // Whether dependents are minimal stages too.
    protected bool isMinimalStage() const nothrow @nogc
    {
        return false;
    }

    package(flint.java) final bool minimalDependents() const nothrow @nogc
    {
        return isMinimalStage();
    }

    package(flint.java) final void completeAsyncWith(Executor executor, SupplyFn supplier)
    {
        executor.execute(new AsyncSupply(this, supplier));
    }

    /// A future completed when every one of `cfs` completes (exceptionally if any does). Its result is null.
    static CompletableFuture!Object allOf(ErasedCompletableFuture[] cfs...)
    {
        return andTree(cfs.dup, 0, cast(int) cfs.length - 1);
    }

    private static CompletableFuture!Object andTree(ErasedCompletableFuture[] cfs, int lo, int hi)
    {
        auto d = new CompletableFuture!Object();
        if (lo > hi)
        {
            d.result_.set(nil());
            return d;
        }
        const mid = (lo + hi) >>> 1;
        ErasedCompletableFuture a = lo == mid ? cfs[lo] : andTree(cfs, lo, mid);
        if (a is null)
            throw new NullPointerException();
        ErasedCompletableFuture b = lo == hi ? a : hi == mid + 1 ? cfs[hi] : andTree(cfs, mid + 1, hi);
        if (b is null)
            throw new NullPointerException();
        Object r, s;
        if ((r = a.result()) is null || (s = b.result()) is null)
            a.bipush(b, new BiRelay(d, a, b));
        else if (auto x = exceptionOf(r))
            d.result_.set(encodeThrowable(x, r));
        else if (auto y = exceptionOf(s))
            d.result_.set(encodeThrowable(y, s));
        else
            d.result_.set(nil());
        return d;
    }

    /// A future completed with the result of whichever of `cfs` completes first. A value of a non-class type is
    /// the engine's box (D-JDK-17).
    static CompletableFuture!Object anyOf(ErasedCompletableFuture[] cfs...)
    {
        const n = cfs.length;
        if (n <= 1)
        {
            auto single = new CompletableFuture!Object();
            if (n == 1)
            {
                if (cfs[0] is null)
                    throw new NullPointerException();
                cfs[0].uniCopyStage(single);
            }
            return single;
        }
        foreach (cf; cfs)
        {
            if (cf is null)
                throw new NullPointerException();
            if (auto r = cf.result())
                return new CompletableFuture!Object(encodeRelay(r));
        }
        auto copy = cfs.dup;
        auto d = new CompletableFuture!Object();
        foreach (cf; copy)
            cf.unipush(new AnyOf(d, cf, copy));
        if (d.result() !is null)
            foreach (cf; copy)
                if (cf.result() is null)
                    cf.cleanStack();
        return d;
    }

    /// An executor that submits each task to `executor` after `delay` of `unit`.
    static Executor delayedExecutor(long delay, TimeUnit unit, Executor executor)
    {
        if (executor is null)
            throw new NullPointerException();
        return new DelayedExecutor(delay, unit, executor);
    }

    /// An executor that submits each task to the default executor after `delay` of `unit`.
    static Executor delayedExecutor(long delay, TimeUnit unit)
    {
        return new DelayedExecutor(delay, unit, asyncPool());
    }

    package(flint.java) final void orTimeoutErased(long timeout, TimeUnit unit)
    {
        if (result() is null)
        {
            auto task = delay(new Timeout(this), timeout, unit);
            uniWhenCompleteStage(null, new CompletableFuture!Object(), (Object v, Throwable x) {
                if (!task.isDone())
                    task.cancel();
            });
        }
    }

    package(flint.java) final void completeOnTimeoutErased(Object value, long timeout, TimeUnit unit)
    {
        if (result() is null)
        {
            auto task = delay(new DelayedCompleter(this, value), timeout, unit);
            uniWhenCompleteStage(null, new CompletableFuture!Object(), (Object v, Throwable x) {
                if (!task.isDone())
                    task.cancel();
            });
        }
    }

    // The default executor for every future (Java's ASYNC_POOL): the common pool when it has more than one
    // worker, else a thread per task.
    package(flint.java) static Executor asyncPool()
    {
        auto existing = asyncPoolSlot.get();
        if (existing !is null)
            return existing;
        Executor chosen;
        if (ForkJoinPool.getCommonPoolParallelism() > 1)
            chosen = ForkJoinPool.commonPool();
        else
            chosen = new ThreadPerTaskExecutor();
        return asyncPoolSlot.setIfAbsent(chosen);
    }

    // Java's screenExecutor: the common pool stands for the default executor when it cannot run tasks in
    // parallel; null is rejected.
    package(flint.java) static Executor screenExecutor(Executor e)
    {
        if (e is null)
            throw new NullPointerException();
        auto pool = cast(ForkJoinPool) e;
        if (pool !is null && pool is ForkJoinPool.commonIfStarted() && ForkJoinPool.getCommonPoolParallelism() <= 1)
            return asyncPool();
        return e;
    }

    package(flint.java) static void asyncSupplyStage(Executor e, ErasedCompletableFuture d, SupplyFn f)
    {
        e.execute(new AsyncSupply(d, f));
    }
}

/// The erased functions a completion applies (D-JDK-17): the typed facade builds them from Java's functional
/// interfaces or D delegates.
package(flint.java) alias MapFn = Object delegate(Object value) @safe;
/// ditto
package(flint.java) alias WhenFn = void delegate(Object value, Throwable ex) @safe;
/// ditto
package(flint.java) alias HandleFn = Object delegate(Object value, Throwable ex) @safe;
/// ditto
package(flint.java) alias RecoverFn = Object delegate(Throwable ex) @safe;
/// ditto
package(flint.java) alias ComposeFn = ErasedCompletableFuture delegate(Object value) @safe;
/// ditto
package(flint.java) alias RecoverComposeFn = ErasedCompletableFuture delegate(Throwable ex) @safe;
/// ditto
package(flint.java) alias BiMapFn = Object delegate(Object a, Object b) @safe;
/// ditto
package(flint.java) alias SupplyFn = Object delegate() @safe;

private Throwable causeOf(Throwable x)
{
    import flint.java.lang.runtimeexception : RuntimeException;

    auto runtime = cast(RuntimeException) x;
    return runtime is null ? null : runtime.getCause();
}

// A dependent action: a fork/join task, so an executor that is a ForkJoinPool runs it as one.
package(flint.java) abstract class Completion : ForkJoinTask!Object, Runnable, AsynchronousCompletionTask
{
    shared ProcessSlot!Completion next;

    /// Perform the action if triggered; the dependent to propagate to, or null.
    abstract ErasedCompletableFuture tryFire(int mode);

    /// Whether the completion may still be triggered.
    abstract bool isLive() nothrow;

    final void run()
    {
        tryFire(ASYNC);
    }

    protected final override bool exec()
    {
        tryFire(ASYNC);
        return false;
    }

    final override Object getRawResult()
    {
        return null;
    }

    protected final override void setRawResult(Object v)
    {
    }
}

// A completion with a source, a dependent and maybe an executor.
private abstract class UniCompletion : Completion
{
    Executor executor;
    ErasedCompletableFuture dep;
    ErasedCompletableFuture src;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src) nothrow @nogc
    {
        this.executor = executor;
        this.dep = dep;
        this.src = src;
    }

    // Whether this thread may run the action now; with an executor, hand the action to it and return false.
    final bool claim()
    {
        auto e = executor;
        if (compareAndSetForkJoinTaskTag(0, 1))
        {
            if (e is null)
                return true;
            executor = null;
            e.execute(this);
        }
        return false;
    }

    final override bool isLive() nothrow
    {
        return dep !is null;
    }
}

private final class UniApply : UniCompletion
{
    MapFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, MapFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null)
            return null;
        if (d.result() is null)
        {
            if (auto x = exceptionOf(r))
                d.completeThrowable(x, r);
            else
            {
                try
                {
                    if (mode <= 0 && !claim())
                        return null;
                    d.completeValueObject(fn(valueOf(r)));
                }
                catch (Exception ex)
                    d.completeThrowable(ex);
            }
        }
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniWhenComplete : UniCompletion
{
    WhenFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, WhenFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null
                || !d.uniWhenComplete(r, fn, mode > 0 ? null : this))
            return null;
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniHandle : UniCompletion
{
    HandleFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, HandleFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null
                || !d.uniHandle(r, fn, mode > 0 ? null : this))
            return null;
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniExceptionally : UniCompletion
{
    RecoverFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, RecoverFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null
                || !d.uniExceptionally(r, fn, mode > 0 ? null : this))
            return null;
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniCompose : UniCompletion
{
    ComposeFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, ComposeFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null)
            return null;
        if (d.result() is null)
        {
            if (auto x = exceptionOf(r))
                d.completeThrowable(x, r);
            else
            {
                try
                {
                    if (mode <= 0 && !claim())
                        return null;
                    d.relayFrom(fn(valueOf(r)), false);
                    if (d.result() is null)
                        return null;
                }
                catch (Exception ex)
                    d.completeThrowable(ex);
            }
        }
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniComposeExceptionally : UniCompletion
{
    RecoverComposeFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src, RecoverComposeFn fn) nothrow @nogc
    {
        super(executor, dep, src);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || fn is null)
            return null;
        if (d.result() is null)
        {
            if (auto x = exceptionOf(r))
            {
                try
                {
                    if (mode <= 0 && !claim())
                        return null;
                    d.relayFrom(fn(x), false);
                    if (d.result() is null)
                        return null;
                }
                catch (Exception ex)
                    d.completeThrowable(ex);
            }
            else
                d.internalComplete(r);
        }
        src = null;
        dep = null;
        fn = null;
        return d.postFire(a, mode);
    }
}

private final class UniRelay : UniCompletion
{
    this(ErasedCompletableFuture dep, ErasedCompletableFuture src) nothrow @nogc
    {
        super(null, dep, src);
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null)
            return null;
        if (d.result() is null)
            d.completeRelay(r);
        src = null;
        dep = null;
        return d.postFire(a, mode);
    }
}

private alias Erased = ErasedCompletableFuture;

// A completion with two sources.
package(flint.java) abstract class BiCompletion : UniCompletion
{
    ErasedCompletableFuture snd;

    this(Executor executor, Erased dep, Erased src, Erased snd) nothrow @nogc
    {
        super(executor, dep, src);
        this.snd = snd;
    }
}

// The second source's handle on a BiCompletion.
private final class CoCompletion : Completion
{
    BiCompletion base;

    this(BiCompletion base) nothrow @nogc
    {
        this.base = base;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        BiCompletion c;
        ErasedCompletableFuture d;
        if ((c = base) is null || (d = c.tryFire(mode)) is null)
            return null;
        base = null;
        return d;
    }

    override bool isLive() nothrow
    {
        auto c = base;
        return c !is null && c.dep !is null;
    }
}

private final class BiApply : BiCompletion
{
    BiMapFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src,
            ErasedCompletableFuture snd, BiMapFn fn) nothrow @nogc
    {
        super(executor, dep, src, snd);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a, b;
        Object r, s;
        if ((a = src) is null || (r = a.result()) is null || (b = snd) is null
                || (s = b.result()) is null || (d = dep) is null || fn is null || !d.biApply(r, s, fn,
                    mode > 0 ? null : this))
            return null;
        src = null;
        snd = null;
        dep = null;
        fn = null;
        return d.postFire(a, b, mode);
    }
}

private final class BiRelay : BiCompletion
{
    this(ErasedCompletableFuture dep, ErasedCompletableFuture src, ErasedCompletableFuture snd) nothrow @nogc
    {
        super(null, dep, src, snd);
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a, b;
        Object r, s;
        if ((a = src) is null || (r = a.result()) is null || (b = snd) is null || (s = b.result()) is null
                || (d = dep) is null)
            return null;
        if (d.result() is null)
        {
            if (auto x = exceptionOf(r))
                d.completeThrowable(x, r);
            else if (auto y = exceptionOf(s))
                d.completeThrowable(y, s);
            else
                d.completeNull();
        }
        src = null;
        snd = null;
        dep = null;
        return d.postFire(a, b, mode);
    }
}

private final class OrApply : BiCompletion
{
    MapFn fn;

    this(Executor executor, ErasedCompletableFuture dep, ErasedCompletableFuture src,
            ErasedCompletableFuture snd, MapFn fn) nothrow @nogc
    {
        super(executor, dep, src, snd);
        this.fn = fn;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a, b;
        Object r;
        if ((a = src) is null || (b = snd) is null || ((r = a.result()) is null && (r = b.result()) is null)
                || (d = dep) is null || fn is null)
            return null;
        if (d.result() is null)
        {
            try
            {
                if (mode <= 0 && !claim())
                    return null;
                if (auto x = exceptionOf(r))
                    d.completeThrowable(x, r);
                else
                    d.completeValueObject(fn(valueOf(r)));
            }
            catch (Exception ex)
                d.completeThrowable(ex);
        }
        src = null;
        snd = null;
        dep = null;
        fn = null;
        return d.postFire(a, b, mode);
    }
}

private final class AnyOf : Completion
{
    ErasedCompletableFuture dep, src;
    ErasedCompletableFuture[] srcs;

    this(ErasedCompletableFuture dep, ErasedCompletableFuture src, ErasedCompletableFuture[] srcs) nothrow @nogc
    {
        this.dep = dep;
        this.src = src;
        this.srcs = srcs;
    }

    override ErasedCompletableFuture tryFire(int mode)
    {
        ErasedCompletableFuture d, a;
        ErasedCompletableFuture[] as;
        Object r;
        if ((a = src) is null || (r = a.result()) is null || (d = dep) is null || (as = srcs) is null)
            return null;
        src = null;
        dep = null;
        srcs = null;
        if (d.completeRelay(r))
        {
            foreach (b; as)
                if (b !is a)
                    b.cleanStack();
            if (mode < 0)
                return d;
            d.postComplete();
        }
        return null;
    }

    override bool isLive() nothrow
    {
        auto d = dep;
        return d !is null && d.result() is null;
    }
}

// supplyAsync, runAsync and completeAsync: compute the dependent's result on an executor.
private final class AsyncSupply : ForkJoinTask!Object, Runnable, AsynchronousCompletionTask
{
    ErasedCompletableFuture dep;
    SupplyFn fn;

    this(ErasedCompletableFuture dep, SupplyFn fn) nothrow @nogc
    {
        this.dep = dep;
        this.fn = fn;
    }

    override Object getRawResult()
    {
        return null;
    }

    override void setRawResult(Object v)
    {
    }

    override bool exec()
    {
        run();
        return false;
    }

    void run()
    {
        auto d = dep;
        auto f = fn;
        if (d is null || f is null)
            return;
        dep = null;
        fn = null;
        if (d.result() is null)
        {
            try
                d.completeValueObject(f());
            catch (Exception ex)
                d.completeThrowable(ex);
        }
        d.postComplete();
    }
}

// A waiting thread's completion: firing it unparks the thread. Java's Signaller.
private final class Signaller : Completion, ForkJoinPool.ManagedBlocker
{
    long nanos;
    immutable long deadline;
    immutable bool interruptible;
    bool interrupted;
    shared ProcessSlot!Thread thread;

    this(bool interruptible, long nanos, long deadline)
    {
        thread.set(Thread.currentThread());
        this.interruptible = interruptible;
        this.nanos = nanos;
        this.deadline = deadline;
    }

    override ErasedCompletableFuture tryFire(int ignore)
    {
        auto w = thread.get();
        if (w !is null)
        {
            thread.set(null);
            unparkThread(w);
        }
        return null;
    }

    bool isReleasable()
    {
        if (Thread.interrupted())
            interrupted = true;
        return (interrupted && interruptible) || (deadline != 0 && (nanos <= 0
                || (nanos = deadline - monotonicNow()) <= 0)) || thread.get() is null;
    }

    bool block()
    {
        while (!isReleasable())
            parkCurrent(false, deadline == 0 ? 0 : nanos);
        return true;
    }

    override bool isLive() nothrow
    {
        return thread.get() !is null;
    }
}

// The default executor when the common pool cannot run tasks in parallel. Java's ThreadPerTaskExecutor.
private final class ThreadPerTaskExecutor : Executor
{
    void execute(Runnable r)
    {
        if (r is null)
            throw new NullPointerException();
        new Thread(r).start();
    }
}

// Java's DelayedExecutor: submit each task to `executor` after the delay.
private final class DelayedExecutor : Executor
{
    private long delayTime;
    private TimeUnit unit;
    private Executor executor;

    this(long delayTime, TimeUnit unit, Executor executor) nothrow @nogc
    {
        this.delayTime = delayTime;
        this.unit = unit;
        this.executor = executor;
    }

    void execute(Runnable r)
    {
        if (r is null)
            throw new NullPointerException();
        delay(new TaskSubmitter(executor, r), delayTime, unit);
    }
}

private final class TaskSubmitter : Runnable
{
    private Executor executor;
    private Runnable action;

    this(Executor executor, Runnable action) nothrow @nogc
    {
        this.executor = executor;
        this.action = action;
    }

    void run()
    {
        executor.execute(action);
    }
}

// orTimeout's action: fail the future with TimeoutException unless it is done.
private final class Timeout : Runnable
{
    private ErasedCompletableFuture f;

    this(ErasedCompletableFuture f) nothrow @nogc
    {
        this.f = f;
    }

    void run()
    {
        if (f !is null && !f.isDone())
            f.completeExceptionally(new TimeoutException());
    }
}

// completeOnTimeout's action: complete the future with the given value unless it is done.
private final class DelayedCompleter : Runnable
{
    private ErasedCompletableFuture f;
    private Object value;

    this(ErasedCompletableFuture f, Object value) nothrow @nogc
    {
        this.f = f;
        this.value = value;
    }

    void run()
    {
        if (f !is null && f.completeValueObject(value))
            f.postComplete();
    }
}

/++
Java's `CompletableFuture<T>`: the typed facade over `ErasedCompletableFuture`. Every dependent-stage method takes
the Java functional interface or the D delegate it stands for (R9), and is a final template (D-JDK-17).
+/
class CompletableFuture(T) : ErasedCompletableFuture, Future!T, CompletionStage!T
{
    /// Java's nested `CompletableFuture.AsynchronousCompletionTask`, hoisted out of the template (R13).
    alias AsynchronousCompletionTask = .AsynchronousCompletionTask;

    /// A new incomplete future.
    this() pure nothrow @nogc
    {
    }

    // A future completed with the encoded result `r`.
    package(flint.java) this(Object r) nothrow @nogc
    {
        super(r);
    }

    /// A future that `supplier` completes on the default executor.
    static CompletableFuture!T supplyAsync(Supplier!T supplier)
    {
        return supplyAsync(nonNull(supplier).asDelegate());
    }

    /// ditto
    static CompletableFuture!T supplyAsync(T delegate() @safe supplier)
    {
        return supplyAsyncOn(asyncPool(), supplier);
    }

    /// A future that `supplier` completes on `executor`.
    static CompletableFuture!T supplyAsync(Supplier!T supplier, Executor executor)
    {
        return supplyAsync(nonNull(supplier).asDelegate(), executor);
    }

    /// ditto
    static CompletableFuture!T supplyAsync(T delegate() @safe supplier, Executor executor)
    {
        return supplyAsyncOn(screenExecutor(executor), supplier);
    }

    private static CompletableFuture!T supplyAsyncOn(Executor e, T delegate() @safe supplier)
    {
        if (supplier is null)
            throw new NullPointerException();
        auto d = new CompletableFuture!T();
        asyncSupplyStage(e, d, () => encodeValue!T(supplier()));
        return d;
    }

    /// A future that completes, with a null result, after `runnable` runs on the default executor.
    static CompletableFuture!Object runAsync(Runnable runnable)
    {
        return runAsyncOn(asyncPool(), runnable);
    }

    /// A future that completes, with a null result, after `runnable` runs on `executor`.
    static CompletableFuture!Object runAsync(Runnable runnable, Executor executor)
    {
        return runAsyncOn(screenExecutor(executor), runnable);
    }

    private static CompletableFuture!Object runAsyncOn(Executor e, Runnable runnable)
    {
        if (runnable is null)
            throw new NullPointerException();
        auto d = new CompletableFuture!Object();
        asyncSupplyStage(e, d, () { runnable.run(); return Object.init; });
        return d;
    }

    /// A future already completed with `value`.
    static CompletableFuture!T completedFuture(T value)
    {
        return new CompletableFuture!T(encodeResult(value));
    }

    /// A future already completed exceptionally with `ex`.
    static CompletableFuture!T failedFuture(Throwable ex)
    {
        if (ex is null)
            throw new NullPointerException();
        return new CompletableFuture!T(new AltResult(ex));
    }

    /// A minimal stage already completed with `value`.
    static CompletionStage!T completedStage(T value)
    {
        return new MinimalStage!T(encodeResult(value));
    }

    /// A minimal stage already completed exceptionally with `ex`.
    static CompletionStage!T failedStage(Throwable ex)
    {
        if (ex is null)
            throw new NullPointerException();
        return new MinimalStage!T(new AltResult(ex));
    }

    private static Object encodeResult(T value)
    {
        auto v = encodeValue!T(value);
        return v is null ? nil() : v;
    }

    /// Wait for the result; `ExecutionException` for a failure, `CancellationException` for cancellation,
    /// `InterruptedException` (flag cleared) for an interrupt.
    T get()
    {
        auto r = result();
        if (r is null)
            r = waitingGet(true);
        return decodeValue!T(reportGet(r));
    }

    /// Wait at most `timeout` of `unit`; `TimeoutException` when the result is not there by then.
    T get(long timeout, TimeUnit unit)
    {
        const nanos = toNanos(unit, timeout);
        auto r = result();
        if (r is null)
            r = timedGet(nanos);
        return decodeValue!T(reportGet(r));
    }

    /// Wait for the result; a failure throws `CompletionException`, cancellation `CancellationException`.
    T join()
    {
        auto r = result();
        if (r is null)
            r = waitingGet(false);
        return decodeValue!T(reportJoin(r));
    }

    /// The result if done (as `join` reports it), otherwise `valueIfAbsent`.
    T getNow(T valueIfAbsent)
    {
        auto r = result();
        return r is null ? valueIfAbsent : decodeValue!T(reportJoin(r));
    }

    /// The result of a future that completed normally; `IllegalStateException` otherwise.
    T resultNow()
    {
        auto r = result();
        if (r !is null && exceptionOf(r) is null)
            return decodeValue!T(valueOf(r));
        throw new IllegalStateException();
    }

    override Throwable exceptionNow()
    {
        return super.exceptionNow();
    }

    /// Complete with `value` if not already done; whether this call completed it.
    bool complete(T value)
    {
        const triggered = completeValueObject(encodeValue!T(value));
        postComplete();
        return triggered;
    }

    override bool completeExceptionally(Throwable ex)
    {
        return super.completeExceptionally(ex);
    }

    override bool cancel(bool mayInterruptIfRunning)
    {
        return super.cancel(mayInterruptIfRunning);
    }

    override bool isDone()
    {
        return super.isDone();
    }

    override bool isCancelled()
    {
        return super.isCancelled();
    }

    override bool isCompletedExceptionally()
    {
        return super.isCompletedExceptionally();
    }

    override FutureState state()
    {
        return super.state();
    }

    override int getNumberOfDependents()
    {
        return super.getNumberOfDependents();
    }

    override void obtrudeException(Throwable ex)
    {
        super.obtrudeException(ex);
    }

    /// Force the result to `value`, whether or not the future is done.
    void obtrudeValue(T value)
    {
        obtrudeResult(encodeResult(value));
    }

    private void obtrudeResult(Object r)
    {
        // A forced result replaces any earlier one, as Java's plain store does.
        result_.set(r);
        postComplete();
    }

    /// This future.
    CompletableFuture!T toCompletableFuture()
    {
        return this;
    }

    /// A new incomplete future of the kind `then*` methods return (a minimal stage for a minimal stage).
    CompletableFuture!U newIncompleteFuture(U)()
    {
        if (minimalDependents())
            return new MinimalStage!U();
        return new CompletableFuture!U();
    }

    /// A new future completed when this one completes normally, with the same value.
    CompletableFuture!T copy()
    {
        auto d = newIncompleteFuture!T();
        uniCopyStage(d);
        return d;
    }

    /// A stage completed with this future's result that does not allow completing or waiting on it.
    CompletionStage!T minimalCompletionStage()
    {
        auto r = result();
        if (r !is null)
            return new MinimalStage!T(encodeRelay(r));
        auto d = new MinimalStage!T();
        uniCopyStage(d);
        return d;
    }

    /// Complete with what `supplier` returns, computed on `executor`; returns this future.
    CompletableFuture!T completeAsync(Supplier!T supplier, Executor executor)
    {
        return completeAsync(nonNull(supplier).asDelegate(), executor);
    }

    /// ditto
    CompletableFuture!T completeAsync(T delegate() @safe supplier, Executor executor)
    {
        if (supplier is null || executor is null)
            throw new NullPointerException();
        completeAsyncWith(executor, () => encodeValue!T(supplier()));
        return this;
    }

    /// Complete with what `supplier` returns, computed on the default executor.
    CompletableFuture!T completeAsync(Supplier!T supplier)
    {
        return completeAsync(supplier, defaultExecutor());
    }

    /// ditto
    CompletableFuture!T completeAsync(T delegate() @safe supplier)
    {
        return completeAsync(supplier, defaultExecutor());
    }

    /// Fail with `TimeoutException` unless done within `timeout` of `unit`; returns this future.
    CompletableFuture!T orTimeout(long timeout, TimeUnit unit)
    {
        orTimeoutErased(timeout, unit);
        return this;
    }

    /// Complete with `value` unless done within `timeout` of `unit`; returns this future.
    CompletableFuture!T completeOnTimeout(T value, long timeout, TimeUnit unit)
    {
        completeOnTimeoutErased(encodeValue!T(value), timeout, unit);
        return this;
    }

    // ---- dependent stages

    /// A stage completed with `fn` of this stage's value.
    CompletableFuture!U thenApply(U)(Function!(T, U) fn)
    {
        return applyStage!U(null, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenApply(U)(U delegate(T) @safe fn)
    {
        return applyStage!U(null, fn);
    }

    /// As `thenApply`, run on the default executor.
    CompletableFuture!U thenApplyAsync(U)(Function!(T, U) fn)
    {
        return applyStage!U(defaultExecutor(), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenApplyAsync(U)(U delegate(T) @safe fn)
    {
        return applyStage!U(defaultExecutor(), fn);
    }

    /// As `thenApply`, run on `executor`.
    CompletableFuture!U thenApplyAsync(U)(Function!(T, U) fn, Executor executor)
    {
        return applyStage!U(screenExecutor(executor), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenApplyAsync(U)(U delegate(T) @safe fn, Executor executor)
    {
        return applyStage!U(screenExecutor(executor), fn);
    }

    private CompletableFuture!U applyStage(U)(Executor e, U delegate(T) @safe fn)
    {
        if (fn is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!U();
        uniApplyStage(e, d, (Object v) => encodeValue!U(fn(decodeValue!T(v))));
        return d;
    }

    /// A stage completed (with null) after `action` consumes this stage's value.
    CompletableFuture!Object thenAccept()(Consumer!T action)
    {
        return acceptStage(null, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAccept()(void delegate(T) @safe action)
    {
        return acceptStage(null, action);
    }

    /// As `thenAccept`, run on the default executor.
    CompletableFuture!Object thenAcceptAsync()(Consumer!T action)
    {
        return acceptStage(defaultExecutor(), nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAcceptAsync()(void delegate(T) @safe action)
    {
        return acceptStage(defaultExecutor(), action);
    }

    /// As `thenAccept`, run on `executor`.
    CompletableFuture!Object thenAcceptAsync()(Consumer!T action, Executor executor)
    {
        return acceptStage(screenExecutor(executor), nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAcceptAsync()(void delegate(T) @safe action, Executor executor)
    {
        return acceptStage(screenExecutor(executor), action);
    }

    private CompletableFuture!Object acceptStage()(Executor e, void delegate(T) @safe action)
    {
        if (action is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!Object();
        uniApplyStage(e, d, (Object v) { action(decodeValue!T(v)); return Object.init; });
        return d;
    }

    /// A stage completed (with null) after `action` runs.
    CompletableFuture!Object thenRun()(Runnable action)
    {
        return runStage(null, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object thenRun()(void delegate() @safe action)
    {
        return runStage(null, action);
    }

    /// As `thenRun`, run on the default executor.
    CompletableFuture!Object thenRunAsync()(Runnable action)
    {
        return runStage(defaultExecutor(), runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object thenRunAsync()(void delegate() @safe action)
    {
        return runStage(defaultExecutor(), action);
    }

    /// As `thenRun`, run on `executor`.
    CompletableFuture!Object thenRunAsync()(Runnable action, Executor executor)
    {
        return runStage(screenExecutor(executor), runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object thenRunAsync()(void delegate() @safe action, Executor executor)
    {
        return runStage(screenExecutor(executor), action);
    }

    private CompletableFuture!Object runStage()(Executor e, void delegate() @safe action)
    {
        if (action is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!Object();
        uniApplyStage(e, d, (Object v) { action(); return Object.init; });
        return d;
    }

    /// A stage completed with `fn` of this and `other`'s values once both complete.
    CompletableFuture!V thenCombine(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn)
    {
        return combineStage!(U, V)(null, other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!V thenCombine(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn)
    {
        return combineStage!(U, V)(null, other, fn);
    }

    /// As `thenCombine`, run on the default executor.
    CompletableFuture!V thenCombineAsync(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn)
    {
        return combineStage!(U, V)(defaultExecutor(), other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!V thenCombineAsync(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn)
    {
        return combineStage!(U, V)(defaultExecutor(), other, fn);
    }

    /// As `thenCombine`, run on `executor`.
    CompletableFuture!V thenCombineAsync(U, V)(CompletionStage!U other, BiFunction!(T, U, V) fn, Executor executor)
    {
        return combineStage!(U, V)(screenExecutor(executor), other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!V thenCombineAsync(U, V)(CompletionStage!U other, V delegate(T, U) @safe fn, Executor executor)
    {
        return combineStage!(U, V)(screenExecutor(executor), other, fn);
    }

    private CompletableFuture!V combineStage(U, V)(Executor e, CompletionStage!U other, V delegate(T, U) @safe fn)
    {
        if (fn is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!V();
        biApplyStage(e, b, d, (Object x, Object y) => encodeValue!V(fn(decodeValue!T(x), decodeValue!U(y))));
        return d;
    }

    /// A stage completed (with null) after `action` consumes this and `other`'s values.
    CompletableFuture!Object thenAcceptBoth(U)(CompletionStage!U other, BiConsumer!(T, U) action)
    {
        return acceptBothStage!U(null, other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAcceptBoth(U)(CompletionStage!U other, void delegate(T, U) @safe action)
    {
        return acceptBothStage!U(null, other, action);
    }

    /// As `thenAcceptBoth`, run on the default executor.
    CompletableFuture!Object thenAcceptBothAsync(U)(CompletionStage!U other, BiConsumer!(T, U) action)
    {
        return acceptBothStage!U(defaultExecutor(), other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAcceptBothAsync(U)(CompletionStage!U other, void delegate(T, U) @safe action)
    {
        return acceptBothStage!U(defaultExecutor(), other, action);
    }

    /// As `thenAcceptBoth`, run on `executor`.
    CompletableFuture!Object thenAcceptBothAsync(U)(CompletionStage!U other, BiConsumer!(T,
            U) action, Executor executor)
    {
        return acceptBothStage!U(screenExecutor(executor), other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object thenAcceptBothAsync(U)(CompletionStage!U other, void delegate(T,
            U) @safe action, Executor executor)
    {
        return acceptBothStage!U(screenExecutor(executor), other, action);
    }

    private CompletableFuture!Object acceptBothStage(U)(Executor e, CompletionStage!U other,
            void delegate(T, U) @safe action)
    {
        if (action is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!Object();
        biApplyStage(e, b, d, (Object x, Object y) {
            action(decodeValue!T(x), decodeValue!U(y));
            return Object.init;
        });
        return d;
    }

    /// A stage completed (with null) after `action` runs once this and `other` complete.
    CompletableFuture!Object runAfterBoth(U)(CompletionStage!U other, Runnable action)
    {
        return runBothStage!U(null, other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterBoth(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return runBothStage!U(null, other, action);
    }

    /// As `runAfterBoth`, run on the default executor.
    CompletableFuture!Object runAfterBothAsync(U)(CompletionStage!U other, Runnable action)
    {
        return runBothStage!U(defaultExecutor(), other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterBothAsync(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return runBothStage!U(defaultExecutor(), other, action);
    }

    /// As `runAfterBoth`, run on `executor`.
    CompletableFuture!Object runAfterBothAsync(U)(CompletionStage!U other, Runnable action, Executor executor)
    {
        return runBothStage!U(screenExecutor(executor), other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterBothAsync(U)(CompletionStage!U other, void delegate() @safe action,
            Executor executor)
    {
        return runBothStage!U(screenExecutor(executor), other, action);
    }

    private CompletableFuture!Object runBothStage(U)(Executor e, CompletionStage!U other, void delegate() @safe action)
    {
        if (action is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!Object();
        biApplyStage(e, b, d, (Object a, Object b) { action(); return Object.init; });
        return d;
    }

    /// A stage completed with `fn` of whichever of this and `other` completes first.
    CompletableFuture!U applyToEither(U)(CompletionStage!T other, Function!(T, U) fn)
    {
        return eitherStage!U(null, other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U applyToEither(U)(CompletionStage!T other, U delegate(T) @safe fn)
    {
        return eitherStage!U(null, other, fn);
    }

    /// As `applyToEither`, run on the default executor.
    CompletableFuture!U applyToEitherAsync(U)(CompletionStage!T other, Function!(T, U) fn)
    {
        return eitherStage!U(defaultExecutor(), other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U applyToEitherAsync(U)(CompletionStage!T other, U delegate(T) @safe fn)
    {
        return eitherStage!U(defaultExecutor(), other, fn);
    }

    /// As `applyToEither`, run on `executor`.
    CompletableFuture!U applyToEitherAsync(U)(CompletionStage!T other, Function!(T, U) fn, Executor executor)
    {
        return eitherStage!U(screenExecutor(executor), other, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U applyToEitherAsync(U)(CompletionStage!T other, U delegate(T) @safe fn, Executor executor)
    {
        return eitherStage!U(screenExecutor(executor), other, fn);
    }

    private CompletableFuture!U eitherStage(U)(Executor e, CompletionStage!T other, U delegate(T) @safe fn)
    {
        if (fn is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!U();
        orApplyStage(e, b, d, (Object v) => encodeValue!U(fn(decodeValue!T(v))));
        return d;
    }

    /// A stage completed (with null) after `action` consumes whichever of this and `other` completes first.
    CompletableFuture!Object acceptEither()(CompletionStage!T other, Consumer!T action)
    {
        return eitherAcceptStage(null, other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object acceptEither()(CompletionStage!T other, void delegate(T) @safe action)
    {
        return eitherAcceptStage(null, other, action);
    }

    /// As `acceptEither`, run on the default executor.
    CompletableFuture!Object acceptEitherAsync()(CompletionStage!T other, Consumer!T action)
    {
        return eitherAcceptStage(defaultExecutor(), other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object acceptEitherAsync()(CompletionStage!T other, void delegate(T) @safe action)
    {
        return eitherAcceptStage(defaultExecutor(), other, action);
    }

    /// As `acceptEither`, run on `executor`.
    CompletableFuture!Object acceptEitherAsync()(CompletionStage!T other, Consumer!T action, Executor executor)
    {
        return eitherAcceptStage(screenExecutor(executor), other, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!Object acceptEitherAsync()(CompletionStage!T other, void delegate(T) @safe action,
            Executor executor)
    {
        return eitherAcceptStage(screenExecutor(executor), other, action);
    }

    private CompletableFuture!Object eitherAcceptStage()(Executor e, CompletionStage!T other,
            void delegate(T) @safe action)
    {
        if (action is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!Object();
        orApplyStage(e, b, d, (Object v) { action(decodeValue!T(v)); return Object.init; });
        return d;
    }

    /// A stage completed (with null) after `action` runs once either this or `other` completes.
    CompletableFuture!Object runAfterEither(U)(CompletionStage!U other, Runnable action)
    {
        return eitherRunStage!U(null, other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterEither(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return eitherRunStage!U(null, other, action);
    }

    /// As `runAfterEither`, run on the default executor.
    CompletableFuture!Object runAfterEitherAsync(U)(CompletionStage!U other, Runnable action)
    {
        return eitherRunStage!U(defaultExecutor(), other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterEitherAsync(U)(CompletionStage!U other, void delegate() @safe action)
    {
        return eitherRunStage!U(defaultExecutor(), other, action);
    }

    /// As `runAfterEither`, run on `executor`.
    CompletableFuture!Object runAfterEitherAsync(U)(CompletionStage!U other, Runnable action, Executor executor)
    {
        return eitherRunStage!U(screenExecutor(executor), other, runnableDelegate(action));
    }

    /// ditto
    CompletableFuture!Object runAfterEitherAsync(U)(CompletionStage!U other,
            void delegate() @safe action, Executor executor)
    {
        return eitherRunStage!U(screenExecutor(executor), other, action);
    }

    private CompletableFuture!Object eitherRunStage(U)(Executor e, CompletionStage!U other,
            void delegate() @safe action)
    {
        if (action is null || other is null)
            throw new NullPointerException();
        auto b = other.toCompletableFuture();
        auto d = newIncompleteFuture!Object();
        orApplyStage(e, b, d, (Object v) { action(); return Object.init; });
        return d;
    }

    /// A stage that completes with the stage `fn` returns for this stage's value.
    CompletableFuture!U thenCompose(U)(Function!(T, CompletionStage!U) fn)
    {
        return composeStage!U(null, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenCompose(U)(CompletionStage!U delegate(T) @safe fn)
    {
        return composeStage!U(null, fn);
    }

    /// As `thenCompose`, run on the default executor.
    CompletableFuture!U thenComposeAsync(U)(Function!(T, CompletionStage!U) fn)
    {
        return composeStage!U(defaultExecutor(), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenComposeAsync(U)(CompletionStage!U delegate(T) @safe fn)
    {
        return composeStage!U(defaultExecutor(), fn);
    }

    /// As `thenCompose`, run on `executor`.
    CompletableFuture!U thenComposeAsync(U)(Function!(T, CompletionStage!U) fn, Executor executor)
    {
        return composeStage!U(screenExecutor(executor), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U thenComposeAsync(U)(CompletionStage!U delegate(T) @safe fn, Executor executor)
    {
        return composeStage!U(screenExecutor(executor), fn);
    }

    private CompletableFuture!U composeStage(U)(Executor e, CompletionStage!U delegate(T) @safe fn)
    {
        if (fn is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!U();
        uniComposeStage(e, d, (Object v) => stageFuture!U(fn(decodeValue!T(v))));
        return d;
    }

    /// A stage with this stage's result, completed after `action` sees the value or the exception.
    CompletableFuture!T whenComplete()(BiConsumer!(T, Throwable) action)
    {
        return whenStage(null, nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!T whenComplete()(void delegate(T, Throwable) @safe action)
    {
        return whenStage(null, action);
    }

    /// As `whenComplete`, run on the default executor.
    CompletableFuture!T whenCompleteAsync()(BiConsumer!(T, Throwable) action)
    {
        return whenStage(defaultExecutor(), nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!T whenCompleteAsync()(void delegate(T, Throwable) @safe action)
    {
        return whenStage(defaultExecutor(), action);
    }

    /// As `whenComplete`, run on `executor`.
    CompletableFuture!T whenCompleteAsync()(BiConsumer!(T, Throwable) action, Executor executor)
    {
        return whenStage(screenExecutor(executor), nonNull(action).asDelegate());
    }

    /// ditto
    CompletableFuture!T whenCompleteAsync()(void delegate(T, Throwable) @safe action, Executor executor)
    {
        return whenStage(screenExecutor(executor), action);
    }

    private CompletableFuture!T whenStage()(Executor e, void delegate(T, Throwable) @safe action)
    {
        if (action is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!T();
        uniWhenCompleteStage(e, d, (Object v, Throwable x) { action(decodeValue!T(v), x); });
        return d;
    }

    /// A stage completed with `fn` of this stage's value or exception.
    CompletableFuture!U handle(U)(BiFunction!(T, Throwable, U) fn)
    {
        return handleStage!U(null, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U handle(U)(U delegate(T, Throwable) @safe fn)
    {
        return handleStage!U(null, fn);
    }

    /// As `handle`, run on the default executor.
    CompletableFuture!U handleAsync(U)(BiFunction!(T, Throwable, U) fn)
    {
        return handleStage!U(defaultExecutor(), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U handleAsync(U)(U delegate(T, Throwable) @safe fn)
    {
        return handleStage!U(defaultExecutor(), fn);
    }

    /// As `handle`, run on `executor`.
    CompletableFuture!U handleAsync(U)(BiFunction!(T, Throwable, U) fn, Executor executor)
    {
        return handleStage!U(screenExecutor(executor), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!U handleAsync(U)(U delegate(T, Throwable) @safe fn, Executor executor)
    {
        return handleStage!U(screenExecutor(executor), fn);
    }

    private CompletableFuture!U handleStage(U)(Executor e, U delegate(T, Throwable) @safe fn)
    {
        if (fn is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!U();
        uniHandleStage(e, d, (Object v, Throwable x) => encodeValue!U(fn(decodeValue!T(v), x)));
        return d;
    }

    /// A stage with this stage's value, or `fn` of its exception.
    CompletableFuture!T exceptionally()(Function!(Throwable, T) fn)
    {
        return recoverStage(null, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionally()(T delegate(Throwable) @safe fn)
    {
        return recoverStage(null, fn);
    }

    /// As `exceptionally`, run on the default executor.
    CompletableFuture!T exceptionallyAsync()(Function!(Throwable, T) fn)
    {
        return recoverStage(defaultExecutor(), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionallyAsync()(T delegate(Throwable) @safe fn)
    {
        return recoverStage(defaultExecutor(), fn);
    }

    /// As `exceptionally`, run on `executor`.
    CompletableFuture!T exceptionallyAsync()(Function!(Throwable, T) fn, Executor executor)
    {
        return recoverStage(screenExecutor(executor), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionallyAsync()(T delegate(Throwable) @safe fn, Executor executor)
    {
        return recoverStage(screenExecutor(executor), fn);
    }

    private CompletableFuture!T recoverStage()(Executor e, T delegate(Throwable) @safe fn)
    {
        if (fn is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!T();
        uniExceptionallyStage(e, d, (Throwable x) => encodeValue!T(fn(x)));
        return d;
    }

    /// A stage with this stage's value, or completing with the stage `fn` returns for its exception.
    CompletableFuture!T exceptionallyCompose()(Function!(Throwable, CompletionStage!T) fn)
    {
        return recoverComposeStage(null, nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionallyCompose()(CompletionStage!T delegate(Throwable) @safe fn)
    {
        return recoverComposeStage(null, fn);
    }

    /// As `exceptionallyCompose`, run on the default executor.
    CompletableFuture!T exceptionallyComposeAsync()(Function!(Throwable, CompletionStage!T) fn)
    {
        return recoverComposeStage(defaultExecutor(), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionallyComposeAsync()(CompletionStage!T delegate(Throwable) @safe fn)
    {
        return recoverComposeStage(defaultExecutor(), fn);
    }

    /// As `exceptionallyCompose`, run on `executor`.
    CompletableFuture!T exceptionallyComposeAsync()(Function!(Throwable, CompletionStage!T) fn, Executor executor)
    {
        return recoverComposeStage(screenExecutor(executor), nonNull(fn).asDelegate());
    }

    /// ditto
    CompletableFuture!T exceptionallyComposeAsync()(CompletionStage!T delegate(Throwable) @safe fn, Executor executor)
    {
        return recoverComposeStage(screenExecutor(executor), fn);
    }

    private CompletableFuture!T recoverComposeStage()(Executor e, CompletionStage!T delegate(Throwable) @safe fn)
    {
        if (fn is null)
            throw new NullPointerException();
        auto d = newIncompleteFuture!T();
        uniComposeExceptionallyStage(e, d, (Throwable x) => stageFuture!T(fn(x)));
        return d;
    }
}

// The future behind a stage a function returned; null stays null (relayFrom throws NullPointerException).
private ErasedCompletableFuture stageFuture(U)(CompletionStage!U stage)
{
    return stage is null ? null : stage.toCompletableFuture();
}

// Java's MinimalStage: a dependent stage that does not allow completing, waiting or inspecting it.
private final class MinimalStage(T) : CompletableFuture!T
{
    this() pure nothrow @nogc
    {
    }

    this(Object r) nothrow @nogc
    {
        super(r);
    }

    protected override bool isMinimalStage() const nothrow @nogc
    {
        return true;
    }

    override T get()
    {
        throw new UnsupportedOperationException();
    }

    override T get(long timeout, TimeUnit unit)
    {
        throw new UnsupportedOperationException();
    }

    override T getNow(T valueIfAbsent)
    {
        throw new UnsupportedOperationException();
    }

    override T join()
    {
        throw new UnsupportedOperationException();
    }

    override T resultNow()
    {
        throw new UnsupportedOperationException();
    }

    override Throwable exceptionNow()
    {
        throw new UnsupportedOperationException();
    }

    override bool complete(T value)
    {
        throw new UnsupportedOperationException();
    }

    override bool completeExceptionally(Throwable ex)
    {
        throw new UnsupportedOperationException();
    }

    override bool cancel(bool mayInterruptIfRunning)
    {
        throw new UnsupportedOperationException();
    }

    override void obtrudeValue(T value)
    {
        throw new UnsupportedOperationException();
    }

    override void obtrudeException(Throwable ex)
    {
        throw new UnsupportedOperationException();
    }

    override bool isDone()
    {
        throw new UnsupportedOperationException();
    }

    override bool isCancelled()
    {
        throw new UnsupportedOperationException();
    }

    override bool isCompletedExceptionally()
    {
        throw new UnsupportedOperationException();
    }

    override FutureState state()
    {
        throw new UnsupportedOperationException();
    }

    override int getNumberOfDependents()
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T completeAsync(Supplier!T supplier, Executor executor)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T completeAsync(T delegate() @safe supplier, Executor executor)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T completeAsync(Supplier!T supplier)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T completeAsync(T delegate() @safe supplier)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T orTimeout(long timeout, TimeUnit unit)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T completeOnTimeout(T value, long timeout, TimeUnit unit)
    {
        throw new UnsupportedOperationException();
    }

    override CompletableFuture!T toCompletableFuture()
    {
        auto r = result();
        if (r !is null)
            return new CompletableFuture!T(encodeRelay(r));
        auto d = new CompletableFuture!T();
        uniCopyStage(d);
        return d;
    }
}

private I nonNull(I)(I fn) if (is(I == interface))
{
    if (fn is null)
        throw new NullPointerException();
    return fn;
}

private void delegate() @safe runnableDelegate(Runnable action)
{
    return &nonNull(action).run;
}

private string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t start = digits.length;
    ulong v = value < 0 ? -cast(ulong) value : cast(ulong) value;
    do
    {
        digits[--start] = cast(char)('0' + v % 10);
        v /= 10;
    }
    while (v);
    return (value < 0 ? "-" : "") ~ digits[start .. $].idup;
}
