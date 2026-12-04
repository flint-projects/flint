// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/ForkJoinTask.java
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
// Modified by the Flint authors: the status word and the waiter list are `flint.conc` process words and slots
// instead of Unsafe fields, waiters park on the logical thread's park permit, the task state lives in the
// non-template `ErasedForkJoinTask` (Java's `ForkJoinTask<?>`, D-JDK-17) under the typed `ForkJoinTask!V`, and a
// failure is rethrown as the same exception object instead of a reflective copy.
/++
Java's `ForkJoinTask`: a lightweight task that a `ForkJoinPool` runs, forked and joined by its workers.

`ErasedForkJoinTask` holds everything that does not depend on the result type: the completion status, the
waiters and the recorded exception, `fork`, the joins, cancellation and the static helpers. `ForkJoinTask!V` adds
the typed result (`join`, `invoke`, `get`, `complete`) and is a `Future!V`. Java's wildcard `ForkJoinTask<?>` is
`ErasedForkJoinTask`, to which every `ForkJoinTask!V` converts implicitly (D-JDK-17).
+/
module flint.java.util.concurrent.forkjointask;

import flint.conc.parklock : monotonicNow;
import flint.conc.slot : ProcessSlot;
import flint.conc.word : ProcessWord;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.util.collection : Collection;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.executionexception : ExecutionException;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;
import flint.java.util.concurrent.future : Future, FutureState, RunnableFuture;
import flint.java.util.concurrent.internal.workqueue : WorkQueue;
import flint.java.util.concurrent.locks.internal.parking : parkCurrent, unparkThread;
import flint.java.util.concurrent.timeoutexception : TimeoutException;
import flint.java.util.list : List;

@safe:

// A node of the waiter list, or the recorded exception (Java's `ForkJoinTask.Aux`).
private final class Aux
{
    Thread thread;
    Throwable ex;
    shared ProcessSlot!Aux next;

    this(Thread thread, Throwable ex) nothrow @nogc
    {
        this.thread = thread;
        this.ex = ex;
    }
}

// The status word: the sign bit means done, ABNORMAL cancelled or failed, THROWN failed; the low 16 bits are the
// user's tag.
package(flint.java) enum int DONE = 1 << 31;
package(flint.java) enum int ABNORMAL = 1 << 16;
package(flint.java) enum int THROWN = 1 << 17;
package(flint.java) enum int SMASK = 0xffff;
package(flint.java) enum int UNCOMPENSATE = 1 << 16;
package(flint.java) enum int POOLSUBMIT = 1 << 18;

// awaitDone's modes.
private enum int RAN = 1;
private enum int INTERRUPTIBLE = 2;
private enum int TIMED = 4;

/++
Java's `ForkJoinTask<?>`: the result-independent part of every fork/join task. A pool's queues hold these; a
`ForkJoinTask!V`, `RecursiveAction`, `CountedCompleter!T` or `CompletableFuture` completion is one.
+/
abstract class ErasedForkJoinTask
{
    private shared ProcessWord status_;
    private shared ProcessSlot!Aux aux_;

    /// A new, not yet completed task.
    this() pure nothrow @nogc
    {
    }

    // The status as Java's int: the word holds it sign-extended.
    package(flint.java) final int status() nothrow @nogc
    {
        return cast(int) status_.get();
    }

    private bool casStatus(int expected, int desired) nothrow @nogc
    {
        return status_.compareAndSet(expected, desired);
    }

    private int getAndBitwiseOrStatus(int bits) nothrow @nogc
    {
        for (;;)
        {
            const s = status();
            if (casStatus(s, s | bits))
                return s;
        }
    }

    package(flint.java) final void markPoolSubmission() nothrow @nogc
    {
        getAndBitwiseOrStatus(POOLSUBMIT);
    }

    // Unpark every waiter, unless the list holds the exception instead.
    private void signalWaiters() nothrow
    {
        for (Aux a; (a = aux_.get()) !is null && a.ex is null;)
        {
            if (aux_.compareAndSet(a, null))
            {
                Thread self = currentThreadOrNull();
                for (; a !is null; a = a.next.get())
                {
                    auto t = a.thread;
                    if (t !is self && t !is null)
                        unparkThread(t);
                }
                break;
            }
        }
    }

    private int setDone() nothrow
    {
        const s = getAndBitwiseOrStatus(DONE) | DONE;
        signalWaiters();
        return s;
    }

    private int trySetCancelled() nothrow
    {
        int s;
        for (;;)
        {
            s = status();
            if (s < 0)
                break;
            if (casStatus(s, s | DONE | ABNORMAL))
            {
                s |= DONE | ABNORMAL;
                break;
            }
        }
        signalWaiters();
        return s;
    }

    package(flint.java) final int trySetThrown(Throwable ex) nothrow
    {
        auto h = new Aux(currentThreadOrNull(), ex);
        Aux p = null;
        bool installed = false;
        int s;
        while ((s = status()) >= 0)
        {
            if (!installed)
            {
                auto a = aux_.get();
                if ((a is null || a.ex is null) && (installed = aux_.compareAndSet(a, h)) == true)
                    p = a;
            }
            if (installed && casStatus(s, s | DONE | ABNORMAL | THROWN))
            {
                s |= DONE | ABNORMAL | THROWN;
                break;
            }
        }
        for (; p !is null; p = p.next.get())
            if (p.thread !is null)
                unparkThread(p.thread);
        return s;
    }

    /// Record `ex` as the task's failure; overridden by tasks that also report it elsewhere.
    protected int trySetException(Throwable ex) nothrow
    {
        return trySetThrown(ex);
    }

    package(flint.java) static bool isExceptionalStatus(int s) pure nothrow @nogc
    {
        return (s & THROWN) != 0;
    }

    /// Run `exec` unless done, recording its completion or failure; the resulting status.
    package(flint.java) final int doExec()
    {
        int s = status();
        if (s >= 0)
        {
            bool completed;
            try
                completed = exec();
            catch (Exception rex)
            {
                s = trySetException(rex);
                completed = false;
            }
            if (completed)
                s = setDone();
        }
        return s;
    }

    // Help, then wait for completion (Java's awaitDone). Returns the status, ABNORMAL when an interruptible wait
    // was interrupted, or 0 when a timed wait expired.
    private int awaitDone(int how, long deadline)
    {
        const timed = (how & TIMED) != 0;
        ForkJoinPool p;
        bool uncompensate;
        int s = helpBeforeWaiting(how, timed, p, uncompensate);
        if (s < 0)
            return s;
        s = parkUntilDone(how, deadline, timed, p);
        if (uncompensate)
            p.uncompensate();
        return s;
    }

    // Run this task if the caller's queue still holds it, or help the pool until it is done: the status when done,
    // else 0 or UNCOMPENSATE (the pool compensated for the caller's blocking).
    private int helpBeforeWaiting(int how, bool timed, out ForkJoinPool p, out bool uncompensate)
    {
        WorkQueue q;
        bool owned;
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
        {
            owned = true;
            q = wt.workQueue;
            p = wt.pool;
        }
        else if ((p = ForkJoinPool.commonIfStarted()) !is null && (how & POOLSUBMIT) == 0)
            q = p.externalQueue();
        if (q is null || p is null)
            return 0;
        int s = 0;
        if (isCountedCompleter())
            s = p.helpComplete(this, q, owned, timed);
        else if ((how & RAN) != 0 || (s = q.tryRemoveAndExec(this, owned)) >= 0)
            s = owned ? p.helpJoin(this, q, timed) : 0;
        uncompensate = s == UNCOMPENSATE;
        return s;
    }

    // Queue the caller as a waiter and park until done, the deadline, or an interrupt of an interruptible wait.
    private int parkUntilDone(int how, long deadline, bool timed, ForkJoinPool p)
    {
        int s;
        if ((s = status()) < 0)
            return s;
        auto t = Thread.currentThread();
        auto node = new Aux(t, null);
        bool queued = false, interrupted = false;
        for (;;)
        {
            if ((s = status()) < 0)
                break;
            if (!queued)
            {
                queued = tryEnqueue(node);
                continue;
            }
            const ns = timed ? deadline - monotonicNow() : 0;
            if (timed && ns <= 0)
            {
                s = 0;
                break;
            }
            if (Thread.interrupted())
            {
                interrupted = true;
                if (endsWaitOnInterrupt(how, p))
                {
                    s = ABNORMAL;
                    break;
                }
                continue;
            }
            // A completion after the status check unparks the node's thread, so this park returns at once.
            parkCurrent(false, ns);
        }
        if (queued)
            leaveWaiters(node, s, interrupted ? t : null);
        return s;
    }

    // After a wait ends: unlink the node of an unfinished wait, or pass the wake-up on and restore an interrupt.
    private void leaveWaiters(Aux node, int s, Thread interrupted) nothrow
    {
        if (s >= 0)
        {
            unlinkWaiter(node);
            return;
        }
        signalWaiters();
        if (interrupted !is null)
            interrupted.interrupt();
    }

    // Push `node` on the waiter list unless the list holds the exception.
    private bool tryEnqueue(Aux node) nothrow @nogc
    {
        auto a = aux_.get();
        if (a !is null && a.ex !is null)
            return false;
        node.next.set(a);
        return aux_.compareAndSet(a, node);
    }

    // An interrupt of a pool submission's waiter cancels it once the pool stops; it ends an interruptible wait.
    private bool endsWaitOnInterrupt(int how, ForkJoinPool p)
    {
        if ((how & POOLSUBMIT) != 0 && p !is null && p.isStopping())
        {
            cancelIgnoringExceptions(this);
            return false;
        }
        return (how & INTERRUPTIBLE) != 0;
    }

    // Remove a cancelled or timed-out waiter's node.
    private void unlinkWaiter(Aux node) nothrow @nogc
    {
        outer: for (Aux a; (a = aux_.get()) !is null && a.ex is null;)
        {
            for (Aux trail = null;;)
            {
                auto next = a.next.get();
                if (a is node)
                {
                    if (trail !is null)
                        trail.next.compareAndSet(trail, next);
                    else if (aux_.compareAndSet(a, next))
                        break outer;
                    break;
                }
                trail = a;
                if ((a = next) is null)
                    break outer;
            }
        }
    }

    /// Cancel `t`, ignoring anything its `cancel` throws.
    package(flint.java) static void cancelIgnoringExceptions(ErasedForkJoinTask t) nothrow
    {
        if (t is null)
            return;
        try
            t.cancel(true);
        catch (Exception)
        {
        }
    }

    // The recorded failure: the same object that was thrown (Java builds a copy through reflection for a waiter
    // on another thread; D-JDK-17).
    private Throwable getThrowableException() nothrow @nogc
    {
        auto a = aux_.get();
        return a is null ? null : a.ex;
    }

    private Throwable exceptionOf(int s)
    {
        Throwable ex = null;
        if ((s & ABNORMAL) != 0 && (ex = getThrowableException()) is null)
            ex = new CancellationException();
        return ex;
    }

    package(flint.java) final void reportException(int s)
    {
        rethrow(getThrowableException());
    }

    private void reportExecutionException(int s)
    {
        Throwable ex = null, rx;
        if (s == ABNORMAL)
            ex = new InterruptedException();
        else if (s >= 0)
            ex = new TimeoutException();
        else if ((rx = getThrowableException()) !is null)
            ex = new ExecutionException(rx);
        rethrow(ex);
    }

    /// Throw `ex`, or `CancellationException` when it is null (Java's `uncheckedThrow`).
    package(flint.java) static void rethrow(Throwable ex)
    {
        if (ex is null)
            throw new CancellationException();
        throw ex;
    }

    // Overridden by `CountedCompleter`: whether awaitDone helps through the completer chain.
    protected bool isCountedCompleter() nothrow @nogc
    {
        return false;
    }

    /// Arrange to run this task asynchronously: in the current worker's queue, or in the common pool.
    package(flint.java) final void forkTask()
    {
        ForkJoinPool p;
        WorkQueue q;
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
        {
            p = wt.pool;
            q = wt.workQueue;
        }
        else
        {
            ForkJoinPool.commonPool().externalPush(this, false);
            return;
        }
        q.push(this, p, true);
    }

    package(flint.java) final void joinTask()
    {
        int s;
        if ((s = status()) >= 0)
            s = awaitDone(s & POOLSUBMIT, 0);
        if ((s & ABNORMAL) != 0)
            reportException(s);
    }

    package(flint.java) final void invokeTask()
    {
        int s;
        if ((s = doExec()) >= 0)
            s = awaitDone(RAN, 0);
        if ((s & ABNORMAL) != 0)
            reportException(s);
    }

    package(flint.java) final void getTask()
    {
        int s;
        if (Thread.interrupted())
            s = ABNORMAL;
        else if ((s = status()) >= 0)
            s = awaitDone((s & POOLSUBMIT) | INTERRUPTIBLE, 0);
        if ((s & ABNORMAL) != 0)
            reportExecutionException(s);
    }

    package(flint.java) final void getTask(long timeout, TimeUnit unit)
    {
        const nanos = toNanos(unit, timeout);
        int s;
        if (Thread.interrupted())
            s = ABNORMAL;
        else if ((s = status()) >= 0 && nanos > 0)
            s = awaitDone((s & POOLSUBMIT) | INTERRUPTIBLE | TIMED, saturatedDeadline(nanos));
        if (s >= 0 || (s & ABNORMAL) != 0)
            reportExecutionException(s);
    }

    /// Fork both tasks and wait for both, rethrowing the first failure (the other is cancelled).
    static void invokeAll(ErasedForkJoinTask t1, ErasedForkJoinTask t2)
    {
        int s1, s2;
        if (t1 is null || t2 is null)
            throw new NullPointerException();
        t2.forkTask();
        if ((s1 = t1.doExec()) >= 0)
            s1 = t1.awaitDone(RAN, 0);
        if ((s1 & ABNORMAL) != 0)
        {
            cancelIgnoringExceptions(t2);
            t1.reportException(s1);
        }
        else
        {
            if ((s2 = t2.status()) >= 0)
                s2 = t2.awaitDone(0, 0);
            if ((s2 & ABNORMAL) != 0)
                t2.reportException(s2);
        }
    }

    /// Fork every task and wait for all, rethrowing the first failure found (the rest are cancelled). A null task
    /// throws `NullPointerException`.
    static void invokeAll(ErasedForkJoinTask[] tasks...)
    {
        invokeAllAt(tasks.length, (size_t i) => tasks[i]);
    }

    /// Fork every task of `tasks` and wait for all; returns `tasks`. Java's `invokeAll(Collection)`.
    static Collection!T invokeAll(T : ErasedForkJoinTask)(Collection!T tasks)
    {
        if (tasks is null)
            throw new NullPointerException();
        if (auto list = cast(List!T) tasks)
        {
            invokeAllAt(list.size(), (size_t i) => cast(ErasedForkJoinTask) list.get(cast(int) i));
            return tasks;
        }
        ErasedForkJoinTask[] copy;
        for (auto it = tasks.iterator(); it.hasNext();)
            copy ~= it.next();
        invokeAllAt(copy.length, (size_t i) => copy[i]);
        return tasks;
    }

    private static void invokeAllAt(size_t count, scope ErasedForkJoinTask delegate(size_t) @safe taskAt)
    {
        Throwable ex = null;
        const last = cast(long) count - 1;
        for (long i = last; i >= 0; --i)
        {
            auto t = taskAt(cast(size_t) i);
            if (t is null)
            {
                ex = new NullPointerException();
                break;
            }
            if (i == 0)
            {
                int s;
                if ((s = t.doExec()) >= 0)
                    s = t.awaitDone(RAN, 0);
                if ((s & ABNORMAL) != 0)
                    ex = t.exceptionOf(s);
                break;
            }
            t.forkTask();
        }
        if (ex is null)
        {
            for (long i = 1; i <= last; ++i)
            {
                auto t = taskAt(cast(size_t) i);
                if (t !is null)
                {
                    int s;
                    if ((s = t.status()) >= 0)
                        s = t.awaitDone(0, 0);
                    if ((s & ABNORMAL) != 0 && (ex = t.exceptionOf(s)) !is null)
                        break;
                }
            }
        }
        if (ex !is null)
        {
            for (long i = 1; i <= last; ++i)
                cancelIgnoringExceptions(taskAt(cast(size_t) i));
            rethrow(ex);
        }
    }

    /// Attempt to cancel the task; true when it ends up cancelled. `mayInterruptIfRunning` has no effect.
    bool cancel(bool mayInterruptIfRunning)
    {
        return (trySetCancelled() & (ABNORMAL | THROWN)) == ABNORMAL;
    }

    /// Whether the task completed, normally, exceptionally or by cancellation.
    bool isDone() nothrow @nogc
    {
        return status() < 0;
    }

    /// Whether the task was cancelled before it completed normally.
    bool isCancelled() nothrow @nogc
    {
        return (status() & (ABNORMAL | THROWN)) == ABNORMAL;
    }

    /// Whether the task threw an exception or was cancelled.
    final bool isCompletedAbnormally() nothrow @nogc
    {
        return (status() & ABNORMAL) != 0;
    }

    /// Whether the task completed without throwing and without being cancelled.
    final bool isCompletedNormally() nothrow @nogc
    {
        return (status() & (DONE | ABNORMAL)) == DONE;
    }

    /// The task's `Future.State`.
    FutureState state() nothrow @nogc
    {
        const s = status();
        return s >= 0 ? FutureState.RUNNING : ((s & (DONE | ABNORMAL)) == DONE) ? FutureState.SUCCESS
            : ((s & (ABNORMAL | THROWN)) == (ABNORMAL | THROWN)) ? FutureState.FAILED : FutureState.CANCELLED;
    }

    /// The exception of a task that failed; `IllegalStateException` otherwise.
    Throwable exceptionNow()
    {
        if ((status() & (ABNORMAL | THROWN)) != (ABNORMAL | THROWN))
            throw new IllegalStateException();
        return getThrowableException();
    }

    /// The exception the task threw, a `CancellationException` if it was cancelled, or null.
    final Throwable getException()
    {
        return exceptionOf(status());
    }

    /// Complete the task abnormally with `ex`; a checked exception is wrapped in `RuntimeException`.
    void completeExceptionally(Throwable ex)
    {
        const unchecked = cast(RuntimeException) ex !is null || cast(Error) ex !is null;
        trySetException(unchecked ? ex : new RuntimeException(ex));
    }

    /// Complete the task normally without setting a value.
    final void quietlyComplete() nothrow
    {
        setDone();
    }

    /// Join without returning the result or throwing its exception.
    final void quietlyJoin()
    {
        int s;
        if ((s = status()) >= 0)
            awaitDone(s & POOLSUBMIT, 0);
    }

    /// Run the task and wait for it without returning the result or throwing its exception.
    final void quietlyInvoke()
    {
        int s;
        if ((s = doExec()) >= 0)
            awaitDone(RAN, 0);
    }

    /// Join for at most `timeout` of `unit`; whether the task is done. Interruption throws `InterruptedException`.
    final bool quietlyJoin(long timeout, TimeUnit unit)
    {
        int s;
        const nanos = toNanos(unit, timeout);
        if (Thread.interrupted())
            s = ABNORMAL;
        else if ((s = status()) >= 0 && nanos > 0)
            s = awaitDone((s & POOLSUBMIT) | INTERRUPTIBLE | TIMED, saturatedDeadline(nanos));
        if (s == ABNORMAL)
            throw new InterruptedException();
        return s < 0;
    }

    /// Join for at most `timeout` of `unit`, ignoring interrupts; whether the task is done.
    final bool quietlyJoinUninterruptibly(long timeout, TimeUnit unit)
    {
        int s;
        const nanos = toNanos(unit, timeout);
        if ((s = status()) >= 0 && nanos > 0)
            s = awaitDone((s & POOLSUBMIT) | TIMED, saturatedDeadline(nanos));
        return s < 0;
    }

    /// Run tasks until the pool the caller works in (or the common pool) is quiescent.
    static void helpQuiesce()
    {
        ForkJoinPool.helpQuiescePool(null, long.max, false);
    }

    /// Reset the task so it can be forked again. Its tag is cleared too, as in Java.
    void reinitialize() nothrow @nogc
    {
        aux_.set(null);
        status_.set(0);
    }

    /// The pool the calling worker belongs to, or null when the caller is not a fork/join worker.
    static ForkJoinPool getPool()
    {
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        return wt is null ? null : wt.pool;
    }

    /// Whether the caller is a fork/join worker thread.
    static bool inForkJoinPool()
    {
        return cast(ForkJoinWorkerThread) Thread.currentThread() !is null;
    }

    /// Unschedule the task if it is still the most recently forked task of the caller's queue.
    bool tryUnfork()
    {
        WorkQueue q;
        bool owned;
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
        {
            owned = true;
            q = wt.workQueue;
        }
        else
            q = ForkJoinPool.commonQueue();
        return q !is null && q.tryUnpush(this, owned);
    }

    /// The number of tasks the caller has forked but not yet run.
    static int getQueuedTaskCount()
    {
        WorkQueue q;
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
            q = wt.workQueue;
        else
            q = ForkJoinPool.commonQueue();
        return q is null ? 0 : q.queueSize();
    }

    /// An estimate of how many more tasks the calling worker holds than other workers might steal.
    static int getSurplusQueuedTaskCount()
    {
        return ForkJoinPool.getSurplusQueuedTaskCount();
    }

    /// Run the task's action; true when it completed normally. Java's `exec`.
    protected abstract bool exec();

    /// The next task the caller would run from its own queue, without unscheduling it.
    protected static ErasedForkJoinTask peekNextLocalTask()
    {
        WorkQueue q;
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
            q = wt.workQueue;
        else
            q = ForkJoinPool.commonQueue();
        return q is null ? null : q.peek();
    }

    /// Unschedule and return the next task of the calling worker's own queue.
    protected static ErasedForkJoinTask pollNextLocalTask()
    {
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        return wt is null ? null : wt.workQueue.nextLocalTask();
    }

    /// Unschedule and return a task the calling worker could run next: its own or a stolen one.
    protected static ErasedForkJoinTask pollTask()
    {
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        return wt is null ? null : wt.pool.nextTaskFor(wt.workQueue);
    }

    /// Unschedule and return an external submission of the calling worker's pool.
    protected static ErasedForkJoinTask pollSubmission()
    {
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        return wt is null ? null : wt.pool.pollSubmissionTask();
    }

    /// The task's 16-bit tag.
    final short getForkJoinTaskTag() nothrow @nogc
    {
        return cast(short) status();
    }

    /// Set the tag; returns the previous one.
    final short setForkJoinTaskTag(short newValue) nothrow @nogc
    {
        for (;;)
        {
            const s = status();
            if (casStatus(s, (s & ~SMASK) | (newValue & SMASK)))
                return cast(short) s;
        }
    }

    /// Set the tag to `update` if it is `expect`.
    final bool compareAndSetForkJoinTaskTag(short expect, short update) nothrow @nogc
    {
        for (;;)
        {
            const s = status();
            if (cast(short) s != expect)
                return false;
            if (casStatus(s, (s & ~SMASK) | (update & SMASK)))
                return true;
        }
    }

    /// A task that runs `runnable`; its result is null.
    static ForkJoinTask!Object adapt(Runnable runnable)
    {
        return new AdaptedRunnableAction(runnable);
    }

    /// A task that runs `runnable` and returns `result`.
    static ForkJoinTask!T adapt(T)(Runnable runnable, T result)
    {
        return new AdaptedRunnable!T(runnable, result);
    }

    /// A task that returns what `callable` returns; a thrown exception fails the task.
    static ForkJoinTask!T adapt(T)(Callable!T callable)
    {
        return new AdaptedCallable!T(callable);
    }

    /// As `adapt(Callable)`, and `cancel(true)` interrupts the thread running the callable.
    static ForkJoinTask!T adaptInterruptible(T)(Callable!T callable)
    {
        return new AdaptedInterruptibleCallable!T(callable);
    }
}

/++
Java's `ForkJoinTask<V>`: an `ErasedForkJoinTask` whose result is a `V`. Subclasses implement `exec`,
`getRawResult` and `setRawResult`, usually through `RecursiveTask`, `RecursiveAction` or `CountedCompleter`.
+/
abstract class ForkJoinTask(V) : ErasedForkJoinTask, Future!V
{
    /// A new task.
    this() pure nothrow @nogc
    {
    }

    /// Schedule the task in the current worker's queue or the common pool; returns this task.
    final ForkJoinTask!V fork()
    {
        forkTask();
        return this;
    }

    /// The result once the task is done; its exception is rethrown, and cancellation throws
    /// `CancellationException`.
    final V join()
    {
        joinTask();
        return getRawResult();
    }

    /// Run the task, wait for it, and return its result or rethrow its exception.
    final V invoke()
    {
        invokeTask();
        return getRawResult();
    }

    /// Wait for the task; a failure throws `ExecutionException` and cancellation `CancellationException`.
    final V get()
    {
        getTask();
        return getRawResult();
    }

    /// Wait at most `timeout` of `unit`; `TimeoutException` when the task is not done by then.
    final V get(long timeout, TimeUnit unit)
    {
        getTask(timeout, unit);
        return getRawResult();
    }

    /// The result of a task that completed normally; `IllegalStateException` otherwise.
    V resultNow()
    {
        if (!isCompletedNormally())
            throw new IllegalStateException();
        return getRawResult();
    }

    override bool cancel(bool mayInterruptIfRunning)
    {
        return super.cancel(mayInterruptIfRunning);
    }

    override FutureState state() nothrow @nogc
    {
        return super.state();
    }

    override bool isDone() nothrow @nogc
    {
        return super.isDone();
    }

    override bool isCancelled() nothrow @nogc
    {
        return super.isCancelled();
    }

    override Throwable exceptionNow()
    {
        return super.exceptionNow();
    }

    /// Complete the task normally with `value`; a `setRawResult` that throws fails it instead.
    void complete(V value)
    {
        try
            setRawResult(value);
        catch (Exception rex)
        {
            trySetException(rex);
            return;
        }
        quietlyComplete();
    }

    /// The result `join` would return, even if the task is not done (then possibly the type's initial value).
    abstract V getRawResult();

    /// Force the result; used by `complete` and by subclasses.
    protected abstract void setRawResult(V value);

    package(flint.java) final void setRawResultFor(V value)
    {
        setRawResult(value);
    }
}

// The adapters `ForkJoinPool` builds for `submit`, `invokeAll` and `newTaskFor`.
package(flint.java) struct AdaptedTasks
{
    static auto callable(T)(Callable!T c)
    {
        return new AdaptedCallable!T(c);
    }

    static auto interruptibleCallable(T)(Callable!T c)
    {
        return new AdaptedInterruptibleCallable!T(c);
    }

    static auto runnable(T)(Runnable r, T result)
    {
        return new AdaptedRunnable!T(r, result);
    }
}

// `ForkJoinTask.adapt(Runnable)`: Java's `ForkJoinTask<Void>`, whose result is null.
private final class AdaptedRunnableAction : ForkJoinTask!Object, RunnableFuture!Object
{
    private Runnable runnable;

    this(Runnable runnable)
    {
        if (runnable is null)
            throw new NullPointerException();
        this.runnable = runnable;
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
        runnable.run();
        return true;
    }

    void run()
    {
        invoke();
    }
}

// `ForkJoinPool.execute(Runnable)`: as AdaptedRunnableAction, and a failure also goes to the worker's
// uncaught-exception handler.
package(flint.java) final class RunnableExecuteAction : ForkJoinTask!Object
{
    private Runnable runnable;

    this(Runnable runnable)
    {
        if (runnable is null)
            throw new NullPointerException();
        this.runnable = runnable;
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
        runnable.run();
        return true;
    }

    override protected int trySetException(Throwable ex) nothrow
    {
        const s = trySetThrown(ex);
        if (isExceptionalStatus(s))
        {
            try
            {
                auto t = Thread.currentThread();
                auto h = t.getUncaughtExceptionHandler();
                if (h !is null)
                    h.uncaughtException(t, ex);
            }
            catch (Exception)
            {
            }
        }
        return s;
    }
}

private final class AdaptedRunnable(T) : ForkJoinTask!T, RunnableFuture!T
{
    private Runnable runnable;
    private T result;

    this(Runnable runnable, T result)
    {
        if (runnable is null)
            throw new NullPointerException();
        this.runnable = runnable;
        this.result = result;
    }

    override T getRawResult()
    {
        return result;
    }

    override void setRawResult(T v)
    {
        result = v;
    }

    override bool exec()
    {
        runnable.run();
        return true;
    }

    void run()
    {
        invoke();
    }
}

private final class AdaptedCallable(T) : ForkJoinTask!T, RunnableFuture!T
{
    private Callable!T callable;
    private T result;

    this(Callable!T callable)
    {
        if (callable is null)
            throw new NullPointerException();
        this.callable = callable;
    }

    override T getRawResult()
    {
        return result;
    }

    override void setRawResult(T v)
    {
        result = v;
    }

    override bool exec()
    {
        result = callable.call();
        return true;
    }

    void run()
    {
        invoke();
    }
}

private final class AdaptedInterruptibleCallable(T) : ForkJoinTask!T, RunnableFuture!T
{
    private Callable!T callable;
    private shared ProcessSlot!Thread runner;
    private T result;

    this(Callable!T callable)
    {
        if (callable is null)
            throw new NullPointerException();
        this.callable = callable;
    }

    override T getRawResult()
    {
        return result;
    }

    override void setRawResult(T v)
    {
        result = v;
    }

    override bool exec()
    {
        Thread.interrupted();
        runner.set(Thread.currentThread());
        scope (exit)
        {
            runner.set(null);
            Thread.interrupted();
        }
        if (!isDone())
            result = callable.call();
        return true;
    }

    void run()
    {
        invoke();
    }

    override bool cancel(bool mayInterruptIfRunning)
    {
        const stat = super.cancel(false);
        Thread t;
        if (mayInterruptIfRunning && (t = runner.get()) !is null)
            t.interrupt();
        return stat;
    }
}

// The caller's Thread, or null when it cannot be created (allocation failure in a nothrow path).
private Thread currentThreadOrNull() nothrow
{
    try
        return Thread.currentThread();
    catch (Exception)
        return null;
}

// `System.nanoTime() + nanos`, saturated.
package(flint.java) long saturatedDeadline(long nanos) nothrow @nogc
{
    const now = monotonicNow();
    return nanos > long.max - now ? long.max : now + nanos;
}
