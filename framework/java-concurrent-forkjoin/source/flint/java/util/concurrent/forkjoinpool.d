// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/ForkJoinPool.java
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
// Modified by the Flint authors: the pool's control state is a registration lock (`flint.conc.parklock`) with
// process-word counters instead of Java's packed `ctl` word; idle workers wait on their park permit in a stack
// under that lock; the work queues are `internal.workqueue`; workers are daemon native threads that run under
// their `ForkJoinWorkerThread` identity, are never trimmed while the pool runs, and wait to be joined once the
// pool terminates (D-JDK-18); the common pool starts no thread until it is first used.
/++
Java's `ForkJoinPool`: an `ExecutorService` for `ForkJoinTask`s, whose workers steal work from each other.

The common pool (`commonPool()`) is created on first use and starts workers only as tasks arrive, up to its
parallelism (the processor count minus one, at least one). A pool created with `new` likewise starts workers on
demand. Workers are bounded by the parallelism plus the spares a blocked worker may add (`managedBlock`, joins),
at most `maximumPoolSize`; the common pool's workers live for the process, and another pool's workers stop once it
terminates and are joined by `awaitTermination` or `close`.
+/
module flint.java.util.concurrent.forkjoinpool;

import flint.conc.parker : Parker;
import flint.conc.parklock : Abandon, monotonicNow, newCondition, newParkLock, ParkCondition, ParkLock, Waited;
import flint.conc.slot : ProcessSlot;
import flint.conc.word : ProcessWord;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.collection : Collection;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.executorservice : ExecutorService;
import flint.java.util.concurrent.forkjointask : AdaptedTasks, ErasedForkJoinTask, ForkJoinTask,
    POOLSUBMIT, RunnableExecuteAction, saturatedDeadline;
import flint.java.util.concurrent.forkjoinworkerthread : DefaultForkJoinWorkerThreadFactory, ForkJoinWorkerThread;
import flint.java.util.concurrent.future : Future, RunnableFuture;
import flint.java.util.concurrent.internal.workqueue : inCompleterTree, WorkQueue;
import flint.java.util.concurrent.locks.internal.parking : currentParker, parkCurrent, parkerOf;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import flint.java.util.function_ : Predicate;
import flint.java.util.list : List;

@safe:

// The run state: SHUTDOWN once shutdown is requested, STOP (the sign bit) once stopping, TERMINATED at the end.
private enum int SHUTDOWN = 1;
private enum int TERMINATED = 2;
private enum int STOP = 1 << 31;

/// The largest parallelism and pool size (Java's `MAX_CAP`).
private enum int maxCap = 0x7fff;

/// The common pool's default number of spare workers (Java's `DEFAULT_COMMON_MAX_SPARES`).
private enum int defaultCommonMaxSpares = 256;

/// The default keep-alive of workers beyond the core size, in milliseconds (Java's `DEFAULT_KEEPALIVE`).
private enum long defaultKeepAlive = 60_000L;

// How long `helpQuiesce`'s backoff park may grow, in nanoseconds.
private enum long maxQuiescePark = 1L << 20;

private shared ProcessSlot!ForkJoinPool commonSlot;
private shared ProcessSlot!(ForkJoinPool.ForkJoinWorkerThreadFactory) defaultFactorySlot;
private shared ProcessWord poolIds;

// The pool's queues: the submission queue at index 0, then every registered worker's queue. Replaced, never
// changed in place, so a scanning worker reads a consistent snapshot without the lock.
private final class QueueTable
{
    WorkQueue[] queues;

    this(WorkQueue[] queues) pure nothrow @nogc
    {
        this.queues = queues;
    }
}

/// A started worker thread, kept until the pool has terminated and joined it.
private final class WorkerHandle
{
    import flint.conc : Background;

    Background thread;
    shared ProcessWord released;
    Parker parker;
}

/// Java's `ForkJoinPool`.
class ForkJoinPool : ExecutorService
{
    /// Creates the worker threads of a pool. Java's `ForkJoinPool.ForkJoinWorkerThreadFactory`.
    interface ForkJoinWorkerThreadFactory
    {
        /// A new worker for `pool`, or null to refuse.
        ForkJoinWorkerThread newThread(ForkJoinPool pool);
    }

    /// A blocking operation that a worker may run while the pool adds a spare worker. Java's
    /// `ForkJoinPool.ManagedBlocker`.
    interface ManagedBlocker
    {
        /// Block, if needed; true when no more blocking is needed.
        bool block();

        /// Whether blocking is unnecessary.
        bool isReleasable();
    }

    private shared ProcessWord parallelism_;
    private immutable int maxSpares;
    private immutable int minRunnable;
    private immutable bool asyncMode;
    private immutable bool isCommon;
    private bool presetSize;
    private ForkJoinWorkerThreadFactory factory;
    private Thread.UncaughtExceptionHandler ueh;
    private Predicate!ForkJoinPool saturate;
    private string workerNamePrefix;

    private shared ProcessWord runState_;
    private shared ProcessWord stealCount_;
    private shared ProcessWord threadIds;
    // Workers counted from creation until they deregister.
    private shared ProcessWord total_;
    // Workers waiting in the idle stack.
    private shared ProcessWord idleCount_;
    // Workers blocked in a join or `managedBlock` that the pool compensated for.
    private shared ProcessWord blocked_;
    private shared ProcessSlot!QueueTable table_;
    private WorkQueue submissions;

    // Guards registration, the idle stack, the worker handles and termination.
    private ParkLock lock_;
    private ParkCondition termination;
    private WorkQueue[] idleStack;
    private WorkerHandle[] handles;

    /// A pool with one worker per processor.
    this()
    {
        this(availableProcessorCount(), defaultForkJoinWorkerThreadFactory, null, false, 0, maxCap,
                1, null, defaultKeepAlive, TimeUnit.MILLISECONDS);
    }

    /// A pool with the given parallelism.
    this(int parallelism)
    {
        this(parallelism, defaultForkJoinWorkerThreadFactory, null, false, 0, maxCap, 1, null,
                defaultKeepAlive, TimeUnit.MILLISECONDS);
    }

    /// A pool with the given parallelism, worker factory, uncaught-exception handler and queue order.
    this(int parallelism, ForkJoinWorkerThreadFactory factory, Thread.UncaughtExceptionHandler handler, bool asyncMode)
    {
        this(parallelism, factory, handler, asyncMode, 0, maxCap, 1, null, defaultKeepAlive, TimeUnit.MILLISECONDS);
    }

    /// A pool with every parameter. `corePoolSize` and the keep-alive are checked but not used: workers start on
    /// demand and are not trimmed (D-JDK-18).
    this(int parallelism, ForkJoinWorkerThreadFactory factory,
            Thread.UncaughtExceptionHandler handler, bool asyncMode, int corePoolSize,
            int maximumPoolSize, int minimumRunnable, Predicate!ForkJoinPool saturate,
            long keepAliveTime, TimeUnit unit)
    {
        const p = parallelism;
        if (p <= 0 || p > maxCap || p > maximumPoolSize || keepAliveTime <= 0)
            throw new IllegalArgumentException();
        if (factory is null)
            throw new NullPointerException();
        parallelism_.set(p);
        this.factory = factory;
        this.ueh = handler;
        this.saturate = saturate;
        this.asyncMode = asyncMode;
        this.isCommon = false;
        this.maxSpares = clamp(maximumPoolSize - p, 0, maxCap);
        this.minRunnable = clamp(minimumRunnable, 0, maxCap);
        this.workerNamePrefix = "ForkJoinPool-" ~ decimal(addAndGet(poolIds, 1)) ~ "-worker-";
        initQueues();
    }

    // The common pool.
    private this(bool forCommonPoolOnly)
    {
        const p = clamp(availableProcessorCount() - 1, 1, maxCap);
        parallelism_.set(p);
        this.factory = defaultForkJoinWorkerThreadFactory;
        this.asyncMode = false;
        this.isCommon = true;
        this.maxSpares = defaultCommonMaxSpares;
        this.minRunnable = 1;
        initQueues();
    }

    private void initQueues()
    {
        lock_ = newParkLock();
        termination = newCondition(lock_);
        submissions = new WorkQueue(null, false);
        table_.set(new QueueTable([submissions]));
    }

    /// The default worker factory.
    static ForkJoinWorkerThreadFactory defaultForkJoinWorkerThreadFactory()
    {
        auto existing = defaultFactorySlot.get();
        if (existing !is null)
            return existing;
        return defaultFactorySlot.setIfAbsent(new DefaultForkJoinWorkerThreadFactory());
    }

    /// The common pool, created on first use. Its `shutdown` and `shutdownNow` have no effect.
    static ForkJoinPool commonPool()
    {
        auto existing = commonSlot.get();
        if (existing !is null)
            return existing;
        return commonSlot.setIfAbsent(new ForkJoinPool(true));
    }

    // The common pool if something has created it.
    package(flint.java) static ForkJoinPool commonIfStarted() nothrow @nogc
    {
        return commonSlot.get();
    }

    // ---- run state

    private int runState() nothrow @nogc
    {
        return cast(int) runState_.get();
    }

    private int getAndBitwiseOrRunState(int bits) nothrow @nogc
    {
        for (;;)
        {
            const s = runState();
            if (runState_.compareAndSet(s, s | bits))
                return s;
        }
    }

    // Whether the pool is stopping or terminated.
    package(flint.java) bool isStopping() nothrow @nogc
    {
        return runState() < 0;
    }

    // ---- workers

    package(flint.java) string nextWorkerThreadName()
    {
        auto prefix = workerNamePrefix is null ? "ForkJoinPool.commonPool-worker-" : workerNamePrefix;
        return prefix ~ decimal(addAndGet(threadIds, 1));
    }

    private Parker lockPool()
    {
        auto self = currentParker();
        lock_.lock(self, long.max, null);
        return self;
    }

    private void unlockPool(Parker self) nothrow @nogc
    {
        lock_.unlock(self);
    }

    // Whether a push should wake or start a worker: some worker is idle, or fewer than parallelism exist.
    package(flint.java) bool wantsWorkers() nothrow @nogc
    {
        return idleCount_.get() > 0 || total_.get() < parallelism_.get();
    }

    /// Wake an idle worker, or start one when fewer than the parallelism exist.
    package(flint.java) void signalWork()
    {
        if (!wantsWorkers() || isStopping())
            return;
        auto self = lockPool();
        WorkQueue woken = null;
        bool create = false;
        if (runState() >= 0)
        {
            if (idleStack.length > 0)
                woken = popIdle();
            else if (total_.get() < parallelism_.get())
            {
                total_.set(total_.get() + 1);
                create = true;
            }
        }
        unlockPool(self);
        if (woken !is null)
            woken.parker.unpark();
        else if (create)
            createWorker();
    }

    // Under the lock: take the most recently idled worker off the stack.
    private WorkQueue popIdle() nothrow @nogc
    {
        auto w = idleStack[$ - 1];
        idleStack = idleStack[0 .. $ - 1];
        w.idle.set(0);
        idleCount_.set(idleCount_.get() - 1);
        return w;
    }

    // Under the lock: remove `w` from the idle stack if it is there.
    private void removeIdle(WorkQueue w) nothrow @nogc
    {
        if (w.idle.get() == 0)
            return;
        foreach (i, q; idleStack)
        {
            if (q is w)
            {
                foreach (j; i + 1 .. idleStack.length)
                    idleStack[j - 1] = idleStack[j];
                idleStack = idleStack[0 .. $ - 1];
                break;
            }
        }
        w.idle.set(0);
        idleCount_.set(idleCount_.get() - 1);
    }

    // Start a worker already counted in `total_`. A factory that throws or returns null uncounts it; its exception
    // is rethrown.
    private bool createWorker()
    {
        Exception failure = null;
        ForkJoinWorkerThread wt = null;
        try
        {
            if (runState() >= 0 && factory !is null && (wt = factory.newThread(this)) !is null)
            {
                if (startWorker(wt))
                    return true;
                failure = new IllegalStateException("unable to create native thread");
            }
        }
        catch (Exception rex)
            failure = rex;
        uncountWorker();
        if (failure !is null)
            throw failure;
        return false;
    }

    private void uncountWorker()
    {
        auto self = lockPool();
        total_.set(total_.get() - 1);
        unlockPool(self);
        tryTerminate(false, false);
    }

    // Start `wt` on a daemon native thread under its own identity; it stays parked after its run until joined.
    private bool startWorker(ForkJoinWorkerThread wt)
    {
        import flint.conc : startManagedBackground;

        auto handle = new WorkerHandle;
        handle.parker = parkerOf(wt);
        wt.workQueue.parker = handle.parker;
        void body() @safe nothrow
        {
            import flint.java.nativethreadidentity : setSpawnedThreadIdentity;

            setSpawnedThreadIdentity(wt);
            try
                wt.run();
            catch (Exception ex)
                reportUncaught(wt, ex);
            wt.markTerminated();
            // Linger, parked, until `awaitTermination` or `close` releases and joins the thread, so it never exits
            // while the process is tearing down the runtime.
            while (handle.released.get() == 0)
                handle.parker.park();
            setSpawnedThreadIdentity(null);
        }

        auto self = lockPool();
        handles ~= handle;
        unlockPool(self);
        import flint.arena : Status;

        return startManagedBackground(&body, handle.thread).code == Status.ok;
    }

    private static void reportUncaught(ForkJoinWorkerThread wt, Exception ex) nothrow
    {
        try
        {
            auto h = wt.getUncaughtExceptionHandler();
            if (h !is null)
                h.uncaughtException(wt, ex);
        }
        catch (Exception)
        {
        }
    }

    package(flint.java) void registerWorker(WorkQueue w)
    {
        auto self = lockPool();
        auto old = table_.get().queues;
        w.poolIndex = cast(int) old.length - 1;
        if (w.parker is null)
            w.parker = parkerOf(w.owner);
        table_.set(new QueueTable(old ~ w));
        unlockPool(self);
    }

    package(flint.java) void deregisterWorker(ForkJoinWorkerThread wt, Throwable ex)
    {
        auto w = wt is null ? null : wt.workQueue;
        auto self = lockPool();
        if (w !is null)
        {
            removeIdle(w);
            WorkQueue[] kept;
            foreach (q; table_.get().queues)
                if (q !is w)
                    kept ~= q;
            table_.set(new QueueTable(kept));
            stealCount_.set(stealCount_.get() + w.steals.get());
        }
        total_.set(total_.get() - 1);
        unlockPool(self);
        if (!tryTerminate(false, false) && w !is null && !w.isEmpty())
            signalWork();
        if (ex !is null)
        {
            if (w !is null)
                for (ErasedForkJoinTask t; (t = w.pop()) !is null;)
                    ErasedForkJoinTask.cancelIgnoringExceptions(t);
            ErasedForkJoinTask.rethrow(ex);
        }
    }

    /// The worker loop: run local tasks, steal, and wait for work until the pool stops.
    package(flint.java) void runWorker(WorkQueue w)
    {
        uint r = cast(uint) w.poolIndex * 0x9E3779B9u + 1;
        for (;;)
        {
            if (isStopping())
                return;
            auto t = w.nextLocalTask();
            if (t !is null)
            {
                t.doExec();
                continue;
            }
            r ^= r << 13;
            r ^= r >> 17;
            r ^= r << 5;
            if ((t = scan(w, r)) !is null)
            {
                w.steals.set(w.steals.get() + 1);
                t.doExec();
                continue;
            }
            if (!awaitWork(w))
                return;
        }
    }

    // Steal one task from any queue but `w`, starting at a random queue; wake another worker when more remain.
    private ErasedForkJoinTask scan(WorkQueue w, uint r)
    {
        auto qs = table_.get().queues;
        const n = qs.length;
        foreach (i; 0 .. n)
        {
            auto q = qs[(r + i) % n];
            if (q is w)
                continue;
            auto t = q.poll();
            if (t !is null)
            {
                if (!q.isEmpty())
                    signalWork();
                return t;
            }
        }
        return null;
    }

    // Idle until signalled; false when the pool is stopping.
    private bool awaitWork(WorkQueue w)
    {
        auto self = lockPool();
        if (runState() < 0)
        {
            unlockPool(self);
            return false;
        }
        w.idle.set(1);
        idleStack ~= w;
        idleCount_.set(idleCount_.get() + 1);
        unlockPool(self);
        for (;;)
        {
            if (hasTasks(false) || w.idle.get() == 0)
                break;
            if (runState() != 0 && tryTerminate(false, false))
                break;
            w.parker.park();
            if (isStopping())
                break;
        }
        self = lockPool();
        removeIdle(w);
        unlockPool(self);
        Thread.interrupted();
        return !isStopping();
    }

    // Whether any queue (only the submission queue when `submissionsOnly`) holds a task.
    private bool hasTasks(bool submissionsOnly) nothrow @nogc
    {
        auto qs = table_.get().queues;
        foreach (i, q; qs)
        {
            if (submissionsOnly && q.owner !is null)
                continue;
            if (!q.isEmpty())
                return true;
        }
        return false;
    }

    // Whether no worker is running a task and no task is queued.
    private bool canStop() nothrow @nogc
    {
        if (runState() < 0)
            return true;
        return total_.get() - idleCount_.get() <= 0 && !hasTasks(false);
    }

    private ErasedForkJoinTask pollScan(bool submissionsOnly)
    {
        if (runState() < 0)
            return null;
        foreach (q; table_.get().queues)
        {
            if (submissionsOnly && q.owner !is null)
                continue;
            if (auto t = q.poll())
                return t;
        }
        return null;
    }

    // Start or continue termination: `now` stops at once (shutdownNow), otherwise once shut down and quiescent.
    // Returns whether the pool is stopping.
    private bool tryTerminate(bool now, bool enable)
    {
        int rs = runState();
        if (rs >= 0)
        {
            if (isCommon)
                return false;
            if (!now)
            {
                if ((rs & SHUTDOWN) == 0)
                {
                    if (!enable)
                        return false;
                    getAndBitwiseOrRunState(SHUTDOWN);
                }
                if (!canStop())
                    return false;
            }
            getAndBitwiseOrRunState(SHUTDOWN | STOP);
        }
        Thread current = Thread.currentThread();
        foreach (q; table_.get().queues)
        {
            for (ErasedForkJoinTask t; (t = q.poll()) !is null;)
                ErasedForkJoinTask.cancelIgnoringExceptions(t);
            if (q.owner !is null && q.owner !is current && !q.owner.isInterrupted())
                q.owner.interrupt();
        }
        auto self = lockPool();
        while (idleStack.length > 0)
            popIdle().parker.unpark();
        if (total_.get() <= 0 && (getAndBitwiseOrRunState(TERMINATED) & TERMINATED) == 0)
            termination.signalAll(self);
        unlockPool(self);
        return true;
    }

    // ---- joins and blocking

    package(flint.java) void uncompensate() nothrow @nogc
    {
        add(blocked_, -1);
    }

    // Account for a worker about to block: wake an idle worker, or start a spare when almost no worker would be
    // left running. Returns UNCOMPENSATE when `uncompensate` must follow, 0 to block without accounting.
    private int tryCompensate(bool canSaturate)
    {
        import flint.java.util.concurrent.forkjointask : UNCOMPENSATE;

        auto self = lockPool();
        const p = cast(int) parallelism_.get();
        const total = cast(int) total_.get();
        const active = total - cast(int) idleCount_.get() - cast(int) blocked_.get();
        WorkQueue woken = null;
        bool create = false;
        int result = UNCOMPENSATE;
        if (runState() < 0)
            result = 0;
        else if (idleStack.length > 0 && active <= p)
            woken = popIdle();
        else if (active > minRunnable && total >= p)
        {
        }
        else if (total < p + maxSpares && total < maxCap)
        {
            total_.set(total + 1);
            create = true;
        }
        else
        {
            bool saturated = canSaturate;
            if (!saturated && saturate !is null)
            {
                unlockPool(self);
                saturated = saturate.test(this);
                self = lockPool();
            }
            if (!saturated)
            {
                unlockPool(self);
                throw new RejectedExecutionException("Thread limit exceeded replacing blocked worker");
            }
            result = 0;
        }
        if (result == UNCOMPENSATE)
            add(blocked_, 1);
        unlockPool(self);
        if (woken !is null)
            woken.parker.unpark();
        else if (create && !createWorker())
        {
            uncompensate();
            result = 0;
        }
        return result;
    }

    /// Help a worker's join of `task`: run its own tasks and steal others until `task` is done; when nothing is
    /// left to run, compensate for blocking. Returns the task's status, or what `tryCompensate` returned.
    package(flint.java) int helpJoin(ErasedForkJoinTask task, WorkQueue w, bool timed)
    {
        if (w is null || task is null)
            return 0;
        uint r = cast(uint) w.poolIndex + 1;
        for (;;)
        {
            int s;
            if ((s = task.status()) < 0)
                return s;
            if (runState() < 0)
                return 0;
            auto t = w.nextLocalTask();
            if (t is null)
            {
                r = r * 1_103_515_245u + 12_345u;
                if ((t = scan(w, r)) !is null)
                    w.steals.set(w.steals.get() + 1);
            }
            if (t !is null)
            {
                t.doExec();
                continue;
            }
            if ((s = task.status()) < 0)
                return s;
            return tryCompensate(timed);
        }
    }

    /// Help complete the `CountedCompleter` `task` from `w` and from the bases of the other queues.
    package(flint.java) int helpComplete(ErasedForkJoinTask task, WorkQueue w, bool owned, bool timed)
    {
        if (w is null || task is null)
            return 0;
        for (;;)
        {
            int s;
            if ((s = w.helpComplete(task, owned, 0)) < 0)
                return s;
            if (auto found = pollCompleterTask(task, w))
            {
                found.doExec();
                continue;
            }
            if ((s = task.status()) < 0)
                return s;
            if (!owned || runState() < 0)
                return 0;
            return tryCompensate(timed);
        }
    }

    // Steal a base task of another queue that belongs to `task`'s completer tree.
    private ErasedForkJoinTask pollCompleterTask(ErasedForkJoinTask task, WorkQueue w)
    {
        foreach (q; table_.get().queues)
        {
            if (q is w)
                continue;
            if (auto found = q.pollIf((ErasedForkJoinTask t) => inCompleterTree(t, task)))
                return found;
        }
        return null;
    }

    // Run tasks until the pool is quiescent or `nanos` pass; 1 when quiescent, 0 on timeout, -1 if interrupted.
    private int helpQuiesce(WorkQueue w, long nanos, bool interruptible)
    {
        const startTime = monotonicNow();
        long parkTime = 0;
        uint r = cast(uint) w.poolIndex + 7;
        for (;;)
        {
            if (runState() < 0)
                return 1;
            for (ErasedForkJoinTask u; (u = w.nextLocalTask()) !is null;)
                u.doExec();
            r = r * 1_103_515_245u + 12_345u;
            auto t = scan(w, r);
            if (t !is null)
            {
                w.steals.set(w.steals.get() + 1);
                t.doExec();
                parkTime = 0;
                continue;
            }
            // Quiescent when no other worker is running and nothing is queued.
            if (total_.get() - idleCount_.get() <= 1 && !hasTasks(false))
                return 1;
            if (interruptible && Thread.interrupted())
                return -1;
            if (monotonicNow() - startTime > nanos)
                return 0;
            parkTime = parkTime == 0 ? 1L << 10 : parkTime < maxQuiescePark ? parkTime << 1 : parkTime;
            parkCurrent(false, parkTime);
        }
    }

    private int externalHelpQuiesce(long nanos, bool interruptible)
    {
        const startTime = monotonicNow();
        for (long parkTime = 0;;)
        {
            auto t = pollScan(false);
            if (t !is null)
            {
                t.doExec();
                parkTime = 0;
            }
            else if (canStop())
                return 1;
            else if (monotonicNow() - startTime > nanos)
                return 0;
            else if (interruptible && Thread.interrupted())
                return -1;
            else
            {
                parkTime = parkTime == 0 ? 1L << 10 : parkTime < maxQuiescePark ? parkTime << 1 : parkTime;
                parkCurrent(false, parkTime);
            }
        }
    }

    package(flint.java) static int helpQuiescePool(ForkJoinPool pool, long nanos, bool interruptible)
    {
        ForkJoinPool p;
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        if (wt !is null && (p = wt.pool) !is null && (p is pool || pool is null))
            return p.helpQuiesce(wt.workQueue, nanos, interruptible);
        else if ((p = pool) !is null || (p = commonIfStarted()) !is null)
            return p.externalHelpQuiesce(nanos, interruptible);
        return 0;
    }

    /// How many more tasks the calling worker holds than other workers are likely to steal.
    package(flint.java) static int getSurplusQueuedTaskCount()
    {
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        ForkJoinPool pool;
        WorkQueue q;
        if (wt is null || (pool = wt.pool) is null || (q = wt.workQueue) is null)
            return 0;
        const n = q.queueSize();
        int p = pool.getParallelism();
        const a = pool.getActiveThreadCount();
        return n - (a > (p >>>= 1) ? 0 : a > (p >>>= 1) ? 1 : a > (p >>>= 1) ? 2 : a > (p >>>= 1) ? 4 : 8);
    }

    package(flint.java) ErasedForkJoinTask nextTaskFor(WorkQueue w)
    {
        ErasedForkJoinTask t;
        if (w is null || (t = w.nextLocalTask()) is null)
            t = pollScan(false);
        return t;
    }

    package(flint.java) ErasedForkJoinTask pollSubmissionTask()
    {
        return pollScan(true);
    }

    // ---- submission

    /// Push `task` to the submission queue; a submission to a pool that is shut down is rejected.
    package(flint.java) void externalPush(ErasedForkJoinTask task, bool isSubmit)
    {
        auto self = currentParker();
        submissions.lock(self);
        if (isSubmit && runState() != 0)
        {
            submissions.unlock(self);
            throw new RejectedExecutionException();
        }
        submissions.push(task, null, false);
        submissions.unlock(self);
        signalWork();
    }

    // The submission queue, used by an external caller to find and help its own submissions.
    package(flint.java) WorkQueue externalQueue() nothrow @nogc
    {
        return submissions;
    }

    // The common pool's submission queue, if the common pool exists.
    package(flint.java) static WorkQueue commonQueue() nothrow @nogc
    {
        auto p = commonIfStarted();
        return p is null ? null : p.submissions;
    }

    private void poolSubmit(bool signalIfEmpty, ErasedForkJoinTask task)
    {
        if (task is null)
            throw new NullPointerException();
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        if (wt !is null && wt.pool is this)
            wt.workQueue.push(task, this, signalIfEmpty);
        else
        {
            task.markPoolSubmission();
            externalPush(task, true);
        }
    }

    /// Run `task`, wait for it and return its result; its exception is rethrown.
    T invoke(T)(ForkJoinTask!T task)
    {
        poolSubmit(true, task);
        return task.join();
    }

    /// Arrange to run `task`.
    void execute(ErasedForkJoinTask task)
    {
        poolSubmit(true, task);
    }

    alias execute = ExecutorService.execute;

    /// Run `task` in the pool; a failure goes to the worker's uncaught-exception handler.
    override void execute(Runnable task)
    {
        if (task is null)
            throw new NullPointerException();
        auto fj = cast(ErasedForkJoinTask) task;
        poolSubmit(true, fj !is null ? fj : new RunnableExecuteAction(task));
    }

    /// Submit `task`; returns it.
    ForkJoinTask!T submit(T)(ForkJoinTask!T task)
    {
        poolSubmit(true, task);
        return task;
    }

    /// Submit a value-returning task.
    ForkJoinTask!T submit(T)(Callable!T task)
    {
        auto f = AdaptedTasks.callable!T(task);
        poolSubmit(true, f);
        return f;
    }

    /// Submit `task`, whose future returns `result`.
    ForkJoinTask!T submit(T)(Runnable task, T result)
    {
        auto f = AdaptedTasks.runnable!T(task, result);
        poolSubmit(true, f);
        return f;
    }

    /// Submit `task`; its future's result is null.
    ForkJoinTask!Object submit(T = Object)(Runnable task) if (is(T == Object))
    {
        if (task is null)
            throw new NullPointerException();
        auto f = cast(ForkJoinTask!Object) task;
        if (f is null)
            f = ErasedForkJoinTask.adapt(task);
        poolSubmit(true, f);
        return f;
    }

    /// Submit `task` to the submission queue even from a worker of this pool.
    ForkJoinTask!T externalSubmit(T)(ForkJoinTask!T task)
    {
        if (task is null)
            throw new NullPointerException();
        task.markPoolSubmission();
        externalPush(task, true);
        return task;
    }

    /// Submit `task` without waking a worker for it.
    ForkJoinTask!T lazySubmit(T)(ForkJoinTask!T task)
    {
        poolSubmit(false, task);
        return task;
    }

    /// Change the target parallelism; returns the previous one.
    int setParallelism(int size)
    {
        if (size < 1 || size > maxCap)
            throw new IllegalArgumentException();
        if (presetSize)
            throw new UnsupportedOperationException("Cannot override System property");
        return cast(int) parallelism_.getAndSet(size);
    }

    /// Run every task and return their futures once all are done.
    List!(Future!T) invokeAll(T)(Collection!(Callable!T) tasks)
    {
        if (tasks is null)
            throw new NullPointerException();
        auto futures = new ArrayList!(Future!T)();
        bool done = false;
        scope (exit)
            if (!done)
                cancelAll(futures);
        for (auto it = tasks.iterator(); it.hasNext();)
        {
            auto f = AdaptedTasks.interruptibleCallable!T(it.next());
            futures.add(f);
            poolSubmit(true, f);
        }
        for (int i = futures.size() - 1; i >= 0; --i)
            (cast(ErasedForkJoinTask) futures.get(i)).quietlyJoin();
        done = true;
        return futures;
    }

    /// As `invokeAll`, cancelling the tasks still running after `timeout` of `unit`.
    List!(Future!T) invokeAll(T)(Collection!(Callable!T) tasks, long timeout, TimeUnit unit)
    {
        if (tasks is null)
            throw new NullPointerException();
        const nanos = toNanos(unit, timeout);
        auto futures = new ArrayList!(Future!T)();
        bool done = false;
        scope (exit)
            if (!done)
                cancelAll(futures);
        for (auto it = tasks.iterator(); it.hasNext();)
        {
            auto f = AdaptedTasks.interruptibleCallable!T(it.next());
            futures.add(f);
            poolSubmit(true, f);
        }
        const startTime = monotonicNow();
        long ns = nanos;
        bool timedOut = ns < 0;
        for (int i = futures.size() - 1; i >= 0; --i)
        {
            auto f = cast(ErasedForkJoinTask) futures.get(i);
            if (!f.isDone())
            {
                if (!timedOut)
                    timedOut = !f.quietlyJoin(ns, TimeUnit.NANOSECONDS);
                if (timedOut)
                    ErasedForkJoinTask.cancelIgnoringExceptions(f);
                else
                    ns = nanos - (monotonicNow() - startTime);
            }
        }
        done = true;
        return futures;
    }

    private static void cancelAll(T)(ArrayList!(Future!T) futures) nothrow
    {
        try
        {
            foreach (i; 0 .. futures.size())
                ErasedForkJoinTask.cancelIgnoringExceptions(cast(ErasedForkJoinTask) futures.get(i));
        }
        catch (Exception)
        {
        }
    }

    /// Run the tasks and return the result of one that completed normally; the others are cancelled.
    T invokeAny(T)(Collection!(Callable!T) tasks)
    {
        return invokeAnyOf!T(tasks, false, 0);
    }

    /// As `invokeAny`, giving up with `TimeoutException` after `timeout` of `unit`.
    T invokeAny(T)(Collection!(Callable!T) tasks, long timeout, TimeUnit unit)
    {
        return invokeAnyOf!T(tasks, true, toNanos(unit, timeout));
    }

    private T invokeAnyOf(T)(Collection!(Callable!T) tasks, bool timed, long nanos)
    {
        if (tasks is null)
            throw new NullPointerException();
        const n = tasks.size();
        if (n <= 0)
            throw new IllegalArgumentException();
        auto root = new InvokeAnyRoot!T(n, this);
        ErasedForkJoinTask[] fs;
        scope (exit)
            foreach (f; fs)
                ErasedForkJoinTask.cancelIgnoringExceptions(f);
        for (auto it = tasks.iterator(); it.hasNext();)
        {
            auto c = it.next();
            if (c is null)
                throw new NullPointerException();
            auto f = new InvokeAnyTask!T(root, c);
            fs ~= f;
            poolSubmit(true, f);
            if (root.isDone())
                break;
        }
        return timed ? root.get(nanos, TimeUnit.NANOSECONDS) : root.get();
    }

    /// The worker factory.
    ForkJoinWorkerThreadFactory getFactory() nothrow @nogc
    {
        return factory;
    }

    /// The handler for workers' uncaught exceptions, or null.
    Thread.UncaughtExceptionHandler getUncaughtExceptionHandler() nothrow @nogc
    {
        return ueh;
    }

    /// The target parallelism.
    int getParallelism() nothrow @nogc
    {
        const p = cast(int) parallelism_.get();
        return p < 1 ? 1 : p;
    }

    /// The common pool's target parallelism.
    static int getCommonPoolParallelism()
    {
        return commonPool().getParallelism();
    }

    /// The number of workers started and not yet terminated.
    int getPoolSize() nothrow @nogc
    {
        return cast(int) total_.get();
    }

    /// Whether workers take their own tasks first in, first out.
    bool getAsyncMode() nothrow @nogc
    {
        return asyncMode;
    }

    /// An estimate of the workers neither idle nor blocked in a join or a managed block.
    int getRunningThreadCount() nothrow @nogc
    {
        const n = total_.get() - idleCount_.get() - blocked_.get();
        return n < 0 ? 0 : cast(int) n;
    }

    /// An estimate of the workers stealing or running tasks.
    int getActiveThreadCount() nothrow @nogc
    {
        const n = total_.get() - idleCount_.get();
        return n < 0 ? 0 : cast(int) n;
    }

    /// Whether every worker is idle and no task is queued.
    bool isQuiescent() nothrow @nogc
    {
        return canStop();
    }

    /// An estimate of the tasks stolen from another worker's queue.
    long getStealCount() nothrow @nogc
    {
        long count = stealCount_.get();
        foreach (q; table_.get().queues)
            count += q.steals.get();
        return count;
    }

    /// An estimate of the tasks in the workers' queues.
    long getQueuedTaskCount() nothrow @nogc
    {
        if ((runState() & TERMINATED) != 0)
            return 0;
        long count = 0;
        foreach (q; table_.get().queues)
            if (q.owner !is null)
                count += q.queueSize();
        return count;
    }

    /// An estimate of the external submissions not yet started.
    int getQueuedSubmissionCount() nothrow @nogc
    {
        return (runState() & TERMINATED) != 0 ? 0 : submissions.queueSize();
    }

    /// Whether any external submission is waiting.
    bool hasQueuedSubmissions() nothrow @nogc
    {
        return hasTasks(true);
    }

    /// Remove and return an unstarted submission, or null.
    protected ErasedForkJoinTask pollSubmission()
    {
        return pollScan(true);
    }

    /// Move every unstarted task to `c`; returns how many.
    protected int drainTasksTo(Collection!ErasedForkJoinTask c)
    {
        int count = 0;
        for (ErasedForkJoinTask t; (t = pollScan(false)) !is null;)
        {
            c.add(t);
            ++count;
        }
        return count;
    }

    /// The pool's state and counts, as Java's `toString` reports them after the identity.
    override string toString()
    {
        long qt = 0, ss = 0;
        foreach (q; table_.get().queues)
        {
            if (q.owner is null)
                ss += q.queueSize();
            else
                qt += q.queueSize();
        }
        const rs = runState();
        string level = "Running";
        if ((rs & TERMINATED) != 0)
            level = "Terminated";
        else if ((rs & STOP) != 0)
            level = "Terminating";
        else if ((rs & SHUTDOWN) != 0)
            level = "Shutting down";
        auto text = "java.util.concurrent.ForkJoinPool[" ~ level;
        text ~= ", parallelism = " ~ decimal(getParallelism()) ~ ", size = " ~ decimal(getPoolSize());
        text ~= ", active = " ~ decimal(getActiveThreadCount()) ~ ", running = " ~ decimal(getRunningThreadCount());
        text ~= ", steals = " ~ decimal(getStealCount()) ~ ", tasks = " ~ decimal(qt);
        return text ~ ", submissions = " ~ decimal(ss) ~ "]";
    }

    /// Start an orderly shutdown: queued tasks still run, new submissions are rejected. No effect on the common
    /// pool.
    override void shutdown()
    {
        tryTerminate(false, true);
    }

    /// Cancel every queued task and stop the workers; returns an empty list. No effect on the common pool.
    override List!Runnable shutdownNow()
    {
        tryTerminate(true, true);
        return new ArrayList!Runnable();
    }

    /// Whether the pool has terminated.
    override bool isTerminated() nothrow @nogc
    {
        return (runState() & TERMINATED) != 0;
    }

    /// Whether the pool is stopping but not yet terminated.
    bool isTerminating() nothrow @nogc
    {
        return (runState() & (STOP | TERMINATED)) == STOP;
    }

    /// Whether shutdown has started.
    override bool isShutdown() nothrow @nogc
    {
        return runState() != 0;
    }

    /// Wait at most `timeout` of `unit` for termination, then join the stopped workers. For the common pool, as
    /// `awaitQuiescence`, and false.
    override bool awaitTermination(long timeout, TimeUnit unit)
    {
        long nanos = toNanos(unit, timeout);
        if (isCommon)
        {
            if (helpQuiescePool(this, nanos, true) < 0)
                throw new InterruptedException();
            return false;
        }
        bool terminated = (runState() & TERMINATED) != 0;
        if (!terminated)
        {
            tryTerminate(false, false);
            const deadline = saturatedDeadline(nanos);
            auto self = lockPool();
            bool interrupted = false;
            {
                import flint.java.util.concurrent.locks.internal.parking : waitInterruptibly;

                for (;;)
                {
                    terminated = (runState() & TERMINATED) != 0;
                    if (terminated || monotonicNow() >= deadline)
                        break;
                    const outcome = waitInterruptibly(true, (Parker me,
                            scope Abandon abandon) @safe nothrow @nogc => termination.await(me, deadline, abandon));
                    if (outcome == Waited.abandoned)
                    {
                        interrupted = true;
                        break;
                    }
                }
            }
            unlockPool(self);
            if (interrupted)
            {
                Thread.interrupted();
                throw new InterruptedException();
            }
        }
        if (terminated)
            joinWorkers();
        return terminated;
    }

    // Release and join every stopped worker thread.
    private void joinWorkers()
    {
        auto self = lockPool();
        auto stopped = handles;
        handles = null;
        unlockPool(self);
        foreach (h; stopped)
        {
            h.released.set(1);
            h.parker.unpark();
            h.thread.join();
        }
    }

    /// Run tasks (as a worker of this pool) or wait until the pool is quiescent or `timeout` passes; whether it
    /// is quiescent.
    bool awaitQuiescence(long timeout, TimeUnit unit)
    {
        return helpQuiescePool(this, toNanos(unit, timeout), false) > 0;
    }

    /// Shut down, wait for termination and join the workers; no effect on the common pool.
    override void close()
    {
        if (isCommon)
            return;
        bool terminated = tryTerminate(false, false) && isTerminated();
        if (!terminated)
        {
            shutdown();
            bool interrupted = false;
            while (!terminated)
            {
                try
                    terminated = awaitTermination(1, TimeUnit.DAYS);
                catch (InterruptedException)
                {
                    if (!interrupted)
                    {
                        shutdownNow();
                        interrupted = true;
                    }
                }
            }
            if (interrupted)
                Thread.currentThread().interrupt();
        }
        else
            joinWorkers();
    }

    /// Run `blocker`, adding a spare worker while it blocks when the caller is a worker of a pool.
    static void managedBlock(ManagedBlocker blocker)
    {
        if (blocker is null)
            throw new NullPointerException();
        auto wt = cast(ForkJoinWorkerThread) Thread.currentThread();
        ForkJoinPool p;
        if (wt !is null && (p = wt.pool) !is null)
            p.compensatedBlock(blocker);
        else
            unmanagedBlock(blocker);
    }

    private void compensatedBlock(ManagedBlocker blocker)
    {
        import flint.java.util.concurrent.forkjointask : UNCOMPENSATE;

        for (;;)
        {
            if (blocker.isReleasable())
                break;
            const comp = tryCompensate(false);
            bool done;
            scope (exit)
                if (comp == UNCOMPENSATE)
                    uncompensate();
            done = blocker.block();
            if (done)
                break;
        }
    }

    private static void unmanagedBlock(ManagedBlocker blocker)
    {
        while (!blocker.isReleasable() && !blocker.block())
        {
        }
    }

    /// A `RunnableFuture` running `runnable` and returning `value`.
    protected RunnableFuture!T newTaskFor(T)(Runnable runnable, T value)
    {
        return AdaptedTasks.runnable!T(runnable, value);
    }

    /// A `RunnableFuture` returning what `callable` returns.
    protected RunnableFuture!T newTaskFor(T)(Callable!T callable)
    {
        return AdaptedTasks.callable!T(callable);
    }
}

// The root of an `invokeAny`: completes with the first normal result, or fails once every task has failed.
private final class InvokeAnyRoot(E) : ForkJoinTask!E
{
    private E result;
    private shared ProcessWord count;
    private ForkJoinPool pool;

    this(int n, ForkJoinPool p) nothrow @nogc
    {
        pool = p;
        count.set(n);
    }

    void tryComplete(Callable!E c)
    {
        Throwable ex = null;
        bool failed;
        if (c is null || Thread.interrupted() || (pool !is null && pool.isStopping()))
            failed = true;
        else if (isDone())
            failed = false;
        else
        {
            try
            {
                complete(c.call());
                failed = false;
            }
            catch (Exception tx)
            {
                ex = tx;
                failed = true;
            }
        }
        if ((pool !is null && pool.isStopping()) || (failed && decrementCount() <= 1))
            trySetThrown(ex !is null ? ex : new CancellationException());
    }

    private long decrementCount() nothrow @nogc
    {
        for (;;)
        {
            const c = count.get();
            if (count.compareAndSet(c, c - 1))
                return c;
        }
    }

    override bool exec()
    {
        return false;
    }

    override E getRawResult()
    {
        return result;
    }

    override void setRawResult(E v)
    {
        result = v;
    }
}

private final class InvokeAnyTask(E) : ForkJoinTask!E
{
    private InvokeAnyRoot!E root;
    private Callable!E callable;
    private shared ProcessSlot!Thread runner;

    this(InvokeAnyRoot!E root, Callable!E callable) nothrow @nogc
    {
        this.root = root;
        this.callable = callable;
    }

    override bool exec()
    {
        Thread.interrupted();
        runner.set(Thread.currentThread());
        root.tryComplete(callable);
        runner.set(null);
        Thread.interrupted();
        return true;
    }

    override bool cancel(bool mayInterruptIfRunning)
    {
        const stat = super.cancel(false);
        Thread t;
        if (mayInterruptIfRunning && (t = runner.get()) !is null)
            t.interrupt();
        return stat;
    }

    override void setRawResult(E v)
    {
    }

    override E getRawResult()
    {
        return E.init;
    }
}

private int availableProcessorCount()
{
    import flint.java.lang.runtime : Runtime;

    return Runtime.getRuntime().availableProcessors();
}

private int clamp(int value, int low, int high) pure nothrow @nogc
{
    return value < low ? low : value > high ? high : value;
}

// Add `delta` to `word`.
private void add(ref shared ProcessWord word, long delta) nothrow @nogc
{
    cast(void) addAndGet(word, delta);
}

// Add `delta` to `word` and return the new value.
private long addAndGet(ref shared ProcessWord word, long delta) nothrow @nogc
{
    for (;;)
    {
        const n = word.get();
        if (word.compareAndSet(n, n + delta))
            return n + delta;
    }
}

private string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t start = digits.length;
    const negative = value < 0;
    ulong v = negative ? -cast(ulong) value : cast(ulong) value;
    do
    {
        digits[--start] = cast(char)('0' + v % 10);
        v /= 10;
    }
    while (v);
    auto text = digits[start .. $].idup;
    return negative ? "-" ~ text : text;
}
