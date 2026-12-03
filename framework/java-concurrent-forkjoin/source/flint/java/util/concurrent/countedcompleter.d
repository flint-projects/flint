// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/CountedCompleter.java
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
// Modified by the Flint authors: the pending count is a `flint.conc` process word, and Java's wildcard
// `CountedCompleter<?>` is the interface `ErasedCountedCompleter`, whose final methods hold the completion
// algorithms once for every result type (D-JDK-17).
/++
Java's `CountedCompleter`: a `ForkJoinTask` that completes when its pending count reaches zero, triggering its
completer in turn. `ErasedCountedCompleter` is Java's `CountedCompleter<?>`: every `CountedCompleter!T` is one.
+/
module flint.java.util.concurrent.countedcompleter;

import flint.conc.word : ProcessWord;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask, ForkJoinTask;
import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;
import flint.java.util.concurrent.internal.workqueue : WorkQueue;

@safe:

/++
Java's `CountedCompleter<?>`: the completer view every `CountedCompleter!T` presents, so a completer tree can
mix result types. The chain operations are written once here, over the per-task primitives.
+/
interface ErasedCountedCompleter
{
    /// The main computation performed by this task.
    void compute();

    /// Called when the pending count reaches zero in `tryComplete`, or from `complete`.
    void onCompletion(ErasedCountedCompleter caller);

    /// Called when this task or a subtask fails with `ex`; true lets the failure propagate to the completer.
    bool onExceptionalCompletion(Throwable ex, ErasedCountedCompleter caller);

    /// The completer given at construction, or null for a root.
    ErasedCountedCompleter getCompleter() nothrow @nogc;

    /// The current pending count.
    int getPendingCount();

    /// Set the pending count.
    void setPendingCount(int count);

    /// Add `delta` to the pending count.
    void addToPendingCount(int delta);

    /// Set the pending count to `count` if it is `expected`.
    bool compareAndSetPendingCount(int expected, int count);

    /// This completer's task.
    ErasedForkJoinTask asForkJoinTask() nothrow @nogc;

    /// Decrement the pending count if it is not zero; returns the count before.
    final int decrementPendingCountUnlessZero()
    {
        int c;
        while ((c = getPendingCount()) != 0 && !compareAndSetPendingCount(c, c - 1))
        {
        }
        return c;
    }

    /// The root of the completer tree: the completer with no completer.
    final ErasedCountedCompleter getRoot()
    {
        ErasedCountedCompleter a = this, p;
        while ((p = a.getCompleter()) !is null)
            a = p;
        return a;
    }

    /// Decrement the pending count, or, if it is zero, run `onCompletion` and try to complete the completer.
    final void tryComplete()
    {
        ErasedCountedCompleter a = this, s = a;
        for (int c;;)
        {
            if ((c = a.getPendingCount()) == 0)
            {
                a.onCompletion(s);
                if ((a = (s = a).getCompleter()) is null)
                {
                    s.asForkJoinTask().quietlyComplete();
                    return;
                }
            }
            else if (a.compareAndSetPendingCount(c, c - 1))
                return;
        }
    }

    /// As `tryComplete`, without calling `onCompletion`.
    final void propagateCompletion()
    {
        ErasedCountedCompleter a = this, s;
        for (int c;;)
        {
            if ((c = a.getPendingCount()) == 0)
            {
                if ((a = (s = a).getCompleter()) is null)
                {
                    s.asForkJoinTask().quietlyComplete();
                    return;
                }
            }
            else if (a.compareAndSetPendingCount(c, c - 1))
                return;
        }
    }

    /// This task when its pending count is zero; otherwise decrement it and return null.
    final ErasedCountedCompleter firstComplete()
    {
        for (int c;;)
        {
            if ((c = getPendingCount()) == 0)
                return this;
            else if (compareAndSetPendingCount(c, c - 1))
                return null;
        }
    }

    /// The completer's `firstComplete`, or, for a root, complete it quietly and return null.
    final ErasedCountedCompleter nextComplete()
    {
        auto p = getCompleter();
        if (p !is null)
            return p.firstComplete();
        asForkJoinTask().quietlyComplete();
        return null;
    }

    /// Complete the root of the tree quietly.
    final void quietlyCompleteRoot()
    {
        for (ErasedCountedCompleter a = this, p;;)
        {
            if ((p = a.getCompleter()) is null)
            {
                a.asForkJoinTask().quietlyComplete();
                return;
            }
            a = p;
        }
    }

    /// Run at most `maxTasks` unprocessed tasks of this completer's tree from the caller's queue, if done.
    final void helpComplete(int maxTasks)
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
        if (q !is null && maxTasks > 0)
            q.helpComplete(asForkJoinTask(), owned, maxTasks);
    }
}

/// Java's `CountedCompleter<T>`: subclasses implement `compute` and usually `onCompletion`.
abstract class CountedCompleter(T) : ForkJoinTask!T, ErasedCountedCompleter
{
    private ErasedCountedCompleter completer;
    private shared ProcessWord pending;

    /// A completer-tree node with `completer` (may be null) and an initial pending count.
    protected this(ErasedCountedCompleter completer, int initialPendingCount) nothrow @nogc
    {
        this.completer = completer;
        pending.set(initialPendingCount);
    }

    /// A completer-tree node with `completer` (may be null) and a pending count of zero.
    protected this(ErasedCountedCompleter completer) nothrow @nogc
    {
        this.completer = completer;
    }

    /// A root with a pending count of zero.
    protected this() nothrow @nogc
    {
    }

    /// The main computation performed by this task.
    abstract void compute();

    /// Does nothing by default.
    void onCompletion(ErasedCountedCompleter caller)
    {
    }

    /// True by default: the failure propagates to the completer.
    bool onExceptionalCompletion(Throwable ex, ErasedCountedCompleter caller)
    {
        return true;
    }

    final ErasedCountedCompleter getCompleter() nothrow @nogc
    {
        return completer;
    }

    final int getPendingCount() nothrow @nogc
    {
        return cast(int) pending.get();
    }

    final void setPendingCount(int count) nothrow @nogc
    {
        pending.set(count);
    }

    final void addToPendingCount(int delta) nothrow @nogc
    {
        for (;;)
        {
            const c = getPendingCount();
            if (pending.compareAndSet(c, cast(int)(c + delta)))
                return;
        }
    }

    final bool compareAndSetPendingCount(int expected, int count) nothrow @nogc
    {
        return pending.compareAndSet(expected, count);
    }

    final ErasedForkJoinTask asForkJoinTask() nothrow @nogc
    {
        return this;
    }

    /// Set the raw result, run `onCompletion`, complete quietly and try to complete the completer.
    override void complete(T rawResult)
    {
        setRawResult(rawResult);
        onCompletion(this);
        quietlyComplete();
        auto p = completer;
        if (p !is null)
            p.tryComplete();
    }

    // Record the failure up the completer chain while `onExceptionalCompletion` allows.
    override protected int trySetException(Throwable ex) nothrow
    {
        ErasedCountedCompleter a = this, p = a;
        for (;;)
        {
            if (!isExceptionalStatus(a.asForkJoinTask().trySetThrown(ex)))
                break;
            bool propagate;
            try
                propagate = a.onExceptionalCompletion(ex, p);
            catch (Exception)
                propagate = false;
            if (!propagate)
                break;
            if ((a = (p = a).getCompleter()) is null || a.asForkJoinTask().isDone())
                break;
        }
        return status();
    }

    override protected bool isCountedCompleter() nothrow @nogc
    {
        return true;
    }

    /// Run `compute`; completion happens through `tryComplete` and its relatives.
    protected final override bool exec()
    {
        compute();
        return false;
    }

    /// The result of the computation; the type's initial value (Java's null) by default.
    override T getRawResult()
    {
        return T.init;
    }

    /// Does nothing by default.
    protected override void setRawResult(T t)
    {
    }
}
