// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The work-stealing deque under `ForkJoinPool` (Java's `ForkJoinPool.WorkQueue`), written for Flint over `flint.conc`
process words and slots, so it compiles no `core.atomic` instances.

A worker's queue has one owner, which pushes and pops at the top; any thread steals at the base. A slot is claimed
by atomically replacing the task with null, so the owner and a thief racing for the last task cannot both take it,
and only the claimant moves `base` (or `top`). The array doubles when full: the owner moves each task out of the
old array with an atomic exchange before it publishes the new one, so a thief holding the old array finds null and
retries. A submission queue (no owner) takes the same operations with its `access` lock held for the owner side.
+/
module flint.java.util.concurrent.internal.workqueue;

import flint.conc.parker : Parker;
import flint.conc.parklock : newParkLock, ParkLock;
import flint.conc.slot : ProcessSlot;
import flint.conc.word : ProcessWord;
import flint.java.util.concurrent.countedcompleter : ErasedCountedCompleter;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask;
import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;

@safe:

// A queue's array of task slots, replaced (never resized in place) when it fills.
private final class TaskArray
{
    shared(ProcessSlot!ErasedForkJoinTask)[] cells;
    long mask;

    this(size_t capacity) nothrow
    {
        cells = new shared(ProcessSlot!ErasedForkJoinTask)[capacity];
        mask = cast(long) capacity - 1;
    }

    ref shared(ProcessSlot!ErasedForkJoinTask) at(long index) return nothrow @nogc
    {
        return cells[cast(size_t)(index & mask)];
    }
}

/// The first array's capacity (Java's `INITIAL_QUEUE_CAPACITY`).
private enum size_t initialCapacity = 1 << 6;

/// How many times a thief re-reads a slot that a racing claimant has emptied before reporting the queue as empty.
private enum int contendedRetries = 64;

/// One work-stealing deque: a worker's own queue, or a pool's submission queue when `owner` is null.
package(flint.java) final class WorkQueue
{
    /// The worker thread that owns the queue, or null for a submission queue.
    ForkJoinWorkerThread owner;
    /// Whether the owner takes its own tasks first in, first out (the pool's async mode).
    bool fifo;
    /// The owner's index in its pool (Java's `getPoolIndex`).
    int poolIndex;

    private shared ProcessWord base_;
    private shared ProcessWord top_;
    private shared ProcessSlot!TaskArray array_;
    // The owner side of a submission queue (push, unpush, remove) runs under this lock.
    private ParkLock access_;
    // 1 while the owner is idle in its pool; the pool reads and writes it under its lock.
    package(flint.java) shared ProcessWord idle;
    // Tasks this worker took from other queues.
    package(flint.java) shared ProcessWord steals;
    // The worker's park permit (null for a submission queue).
    package(flint.java) Parker parker;

    /// A queue owned by `owner` (null for a submission queue).
    this(ForkJoinWorkerThread owner, bool fifo) nothrow
    {
        this.owner = owner;
        this.fifo = fifo;
        array_.set(new TaskArray(initialCapacity));
        base_.set(1);
        top_.set(1);
        if (owner is null)
            access_ = newParkLock();
    }

    /// Whether this is a submission queue, whose owner side needs `lock`.
    bool shared_() const nothrow @nogc
    {
        return owner is null;
    }

    /// Take the submission queue's lock as `self`.
    void lock(Parker self) nothrow @nogc
    {
        access_.lock(self, long.max, null);
    }

    /// Take the submission queue's lock if it is free.
    bool tryLock(Parker self) nothrow @nogc
    {
        return access_.tryLock(self);
    }

    /// Release the submission queue's lock.
    void unlock(Parker self) nothrow @nogc
    {
        access_.unlock(self);
    }

    /// The number of queued tasks (an estimate while others run).
    int queueSize() nothrow @nogc
    {
        const n = top_.get() - base_.get();
        return n <= 0 ? 0 : n > int.max ? int.max : cast(int) n;
    }

    /// Whether the queue appears empty.
    bool isEmpty() nothrow @nogc
    {
        return top_.get() - base_.get() <= 0;
    }

    /// Push `task` at the top (owner, or a submission queue's lock holder). Signals `pool` when the queue was
    /// empty, so an idle worker comes to take it.
    void push(ErasedForkJoinTask task, ForkJoinPool pool, bool signalIfEmpty)
    {
        const s = top_.get();
        const b = base_.get();
        auto a = array_.get();
        if (s - b >= a.mask)
            a = grow(a, b, s);
        a.at(s).set(task);
        top_.set(s + 1);
        if (pool !is null && ((signalIfEmpty && s - b <= 0) || pool.wantsWorkers()))
            pool.signalWork();
    }

    // Double the array, moving each task out of the old one with an exchange, then publish the new one.
    private TaskArray grow(TaskArray old, long b, long s) nothrow
    {
        auto bigger = new TaskArray(old.cells.length * 2);
        for (long i = b; i < s; ++i)
        {
            auto t = old.at(i).getAndSet(null);
            if (t !is null)
                bigger.at(i).set(t);
        }
        array_.set(bigger);
        return bigger;
    }

    /// The owner's next task: the top one (LIFO), or the base one in FIFO mode; null when empty.
    ErasedForkJoinTask nextLocalTask() nothrow @nogc
    {
        return fifo ? poll() : pop();
    }

    /// Pop the top task (owner side).
    ErasedForkJoinTask pop() nothrow @nogc
    {
        for (;;)
        {
            const s = top_.get() - 1;
            if (s < base_.get())
                return null;
            auto a = array_.get();
            auto t = a.at(s).get();
            if (t is null)
            {
                // A thief claimed the last task and has not moved `base` past it yet.
                if (base_.get() > s)
                    return null;
                continue;
            }
            if (a.at(s).compareAndSet(t, null))
            {
                top_.set(s);
                return t;
            }
        }
    }

    /// Steal the base task; null when the queue is empty or contended.
    ErasedForkJoinTask poll() nothrow @nogc
    {
        int retries = contendedRetries;
        for (;;)
        {
            const b = base_.get();
            auto a = array_.get();
            if (top_.get() - b <= 0)
                return null;
            auto t = a.at(b).get();
            if (base_.get() != b)
                continue;
            if (t is null)
            {
                if (array_.get() !is a)
                    continue;
                if (--retries <= 0)
                    return null;
                continue;
            }
            if (a.at(b).compareAndSet(t, null))
            {
                base_.compareAndSet(b, b + 1);
                return t;
            }
        }
    }

    /// Steal the base task if `accept` takes it; null otherwise.
    ErasedForkJoinTask pollIf(scope bool delegate(ErasedForkJoinTask) @safe nothrow accept) nothrow
    {
        for (;;)
        {
            const b = base_.get();
            auto a = array_.get();
            if (top_.get() - b <= 0)
                return null;
            auto t = a.at(b).get();
            if (base_.get() != b || array_.get() !is a)
                continue;
            if (t is null || !accept(t))
                return null;
            if (a.at(b).compareAndSet(t, null))
            {
                base_.compareAndSet(b, b + 1);
                return t;
            }
        }
    }

    /// The task the owner would take next, without removing it.
    ErasedForkJoinTask peek() nothrow @nogc
    {
        auto a = array_.get();
        long p = top_.get(), b = base_.get();
        if (p == b)
            return null;
        if (!fifo)
            return a.at(p - 1).get();
        for (; p - b > 0; ++b)
        {
            auto t = a.at(b).get();
            if (t !is null)
                return t;
        }
        return null;
    }

    /// Remove `task` if it is the top task (owner, or with the submission lock taken here).
    bool tryUnpush(ErasedForkJoinTask task, bool owned)
    {
        if (task is null)
            return false;
        Parker self;
        if (!owned)
        {
            self = currentParkerOf();
            if (!tryLock(self))
                return false;
        }
        scope (exit)
            if (!owned)
                unlock(self);
        const p = top_.get();
        if (p == base_.get())
            return false;
        auto a = array_.get();
        if (a.at(p - 1).get() !is task || !a.at(p - 1).compareAndSet(task, null))
            return false;
        top_.set(p - 1);
        return true;
    }

    /// Find `task` in the queue, remove it and run it; its status, or 0 when it is not here.
    int tryRemoveAndExec(ErasedForkJoinTask task, bool owned)
    {
        if (task is null)
            return 0;
        Parker self;
        if (!owned)
        {
            self = currentParkerOf();
            if (!tryLock(self))
                return 0;
        }
        bool locked = !owned;
        scope (exit)
            if (locked)
                unlock(self);
        auto a = array_.get();
        const p = top_.get();
        const s = p - 1;
        for (long i = s, d = p - base_.get(); d > 0; --i, --d)
        {
            auto t = a.at(i).get();
            if (t is task)
            {
                if (!a.at(i).compareAndSet(task, null))
                    return 0;
                if (i != s && i == base_.get())
                    base_.compareAndSet(i, i + 1);
                else
                {
                    for (long j = i; j != s; ++j)
                        a.at(j).set(a.at(j + 1).getAndSet(null));
                    top_.set(s);
                }
                if (locked)
                {
                    unlock(self);
                    locked = false;
                }
                return task.doExec();
            }
            if (t is null)
                break;
        }
        return 0;
    }

    /// Run top tasks that belong to `task`'s completer tree (at most `limit`, 0 for no limit); `task`'s status.
    int helpComplete(ErasedForkJoinTask task, bool owned, int limit)
    {
        if (task is null)
            return 0;
        Parker self = owned ? null : currentParkerOf();
        for (;;)
        {
            int status = task.status();
            if (status < 0)
                return status;
            if (!owned && !tryLock(self))
                return status;
            const p = top_.get();
            auto a = array_.get();
            ErasedForkJoinTask t = p == base_.get() ? null : a.at(p - 1).get();
            if (t is null || !inCompleterTree(t, task) || !a.at(p - 1).compareAndSet(t, null))
            {
                if (!owned)
                    unlock(self);
                return task.status();
            }
            top_.set(p - 1);
            if (!owned)
                unlock(self);
            t.doExec();
            if (limit != 0 && --limit == 0)
                return task.status();
        }
    }
}

/// Whether `t` is a `CountedCompleter` whose completer chain reaches `root`.
package(flint.java) bool inCompleterTree(ErasedForkJoinTask t, ErasedForkJoinTask root) nothrow
{
    auto f = cast(ErasedCountedCompleter) t;
    if (f is null)
        return false;
    for (;;)
    {
        if (f.asForkJoinTask() is root)
            return true;
        f = f.getCompleter();
        if (f is null)
            return false;
    }
}

// The caller's park permit, which identifies it to the submission lock.
private Parker currentParkerOf()
{
    import flint.java.util.concurrent.locks.internal.parking : currentParker;

    return currentParker();
}
