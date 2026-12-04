// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `java.util.concurrent.ThreadPoolExecutor` and its four rejection policies, written for Flint from the Java SE 21
specification on `ReentrantLock`/`Condition` and `flint:java` threads (the porter refuses OpenJDK's class: its
private `Worker` extends `AbstractQueuedSynchronizer` and nested classes are R13-pending).

Each worker is a real thread created by the pool's `ThreadFactory`; there are never more than `maximumPoolSize`.
The pool state, the worker count and the worker set live under one `mainLock` instead of OpenJDK's packed `ctl`
word; idle workers wait in the work queue and are interrupted to notice shutdown, pool resizing and timeouts, as in
Java. A worker that exits records its thread, and `awaitTermination` (so `close` too) joins every recorded thread
once the pool has terminated, so no worker outlives a completed close.
+/
module flint.java.util.concurrent.threadpoolexecutor;

import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.list : List;
import flint.java.util.queue : Queue;
import flint.java.util.concurrent : TimeUnit, convert, toNanos;
import flint.java.util.concurrent.abstractexecutorservice : AbstractExecutorService;
import flint.java.util.concurrent.blockingqueue : BlockingQueue;
import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.executorservice : ExecutorService, closeService;
import flint.java.util.concurrent.future : Future;
import flint.java.util.concurrent.locks.contracts : Condition;
import flint.java.util.concurrent.locks.reentrantlock : ReentrantLock;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import flint.java.util.concurrent.rejectedexecutionhandler : RejectedExecutionHandler;
import flint.java.util.concurrent.threadfactory : ThreadFactory;

@safe:

/// Java's `ThreadPoolExecutor`.
class ThreadPoolExecutor : AbstractExecutorService
{
    // Java's run states, in order.
    package(flint.java.util.concurrent) enum int RUNNING = 0;
    package(flint.java.util.concurrent) enum int SHUTDOWN = 1;
    package(flint.java.util.concurrent) enum int STOP = 2;
    package(flint.java.util.concurrent) enum int TIDYING = 3;
    package(flint.java.util.concurrent) enum int TERMINATED = 4;

    // Java's CAPACITY: the largest worker count `ctl` can hold.
    private enum int countMask = (1 << 29) - 1;

    private BlockingQueue!Runnable workQueue;
    package(flint.java.util.concurrent) ReentrantLock mainLock;
    private Condition termination;
    private Worker[] workers;
    private Thread[] retired;
    package(flint.java.util.concurrent) int runState = RUNNING;
    private int workerCount;
    private int largestPoolSize;
    private long completedTaskCount;
    private ThreadFactory threadFactory;
    private RejectedExecutionHandler handler;
    private long keepAliveNanos;
    private bool allowCoreTimeOut;
    private int corePoolSize;
    private int maximumPoolSize;

    /// Java's `submit(Runnable)`, from `AbstractExecutorService`.
    alias submit = AbstractExecutorService.submit;

    /// Java's generic `submit` forms: `ExecutorService`'s member templates, which a class member named `submit`
    /// would otherwise hide.
    Future!T submit(T)(Callable!T task)
    {
        ExecutorService self = this;
        return self.submit(task);
    }

    /// ditto
    Future!T submit(T)(Runnable task, T result)
    {
        ExecutorService self = this;
        return self.submit(task, result);
    }

    /// A pool with the default thread factory and `AbortPolicy`.
    this(int corePoolSize, int maximumPoolSize, long keepAliveTime, TimeUnit unit, BlockingQueue!Runnable workQueue)
    {
        this(corePoolSize, maximumPoolSize, keepAliveTime, unit, workQueue, defaultFactory(), new AbortPolicy());
    }

    /// A pool with `threadFactory` and `AbortPolicy`.
    this(int corePoolSize, int maximumPoolSize, long keepAliveTime, TimeUnit unit,
            BlockingQueue!Runnable workQueue, ThreadFactory threadFactory)
    {
        this(corePoolSize, maximumPoolSize, keepAliveTime, unit, workQueue, threadFactory, new AbortPolicy());
    }

    /// A pool with the default thread factory and `handler`.
    this(int corePoolSize, int maximumPoolSize, long keepAliveTime, TimeUnit unit,
            BlockingQueue!Runnable workQueue, RejectedExecutionHandler handler)
    {
        this(corePoolSize, maximumPoolSize, keepAliveTime, unit, workQueue, defaultFactory(), handler);
    }

    /// A pool. `IllegalArgumentException` when `corePoolSize < 0`, `keepAliveTime < 0`, `maximumPoolSize <= 0` or
    /// `maximumPoolSize < corePoolSize`; `NullPointerException` when the queue, the factory or the handler is null.
    this(int corePoolSize, int maximumPoolSize, long keepAliveTime, TimeUnit unit,
            BlockingQueue!Runnable workQueue, ThreadFactory threadFactory, RejectedExecutionHandler handler)
    {
        if (corePoolSize < 0 || maximumPoolSize <= 0 || maximumPoolSize < corePoolSize || keepAliveTime < 0)
            throw new IllegalArgumentException;
        if (workQueue is null || threadFactory is null || handler is null)
            throw new NullPointerException;
        this.corePoolSize = corePoolSize;
        this.maximumPoolSize = maximumPoolSize;
        this.workQueue = workQueue;
        this.keepAliveNanos = toNanos(unit, keepAliveTime);
        this.threadFactory = threadFactory;
        this.handler = handler;
        mainLock = new ReentrantLock();
        termination = mainLock.newCondition();
    }

    // ---- execution ----

    /// Run `command` on some pool thread, or hand it to the rejection handler when the pool is shut down or
    /// saturated. `NullPointerException` for null.
    override void execute(Runnable command)
    {
        if (command is null)
            throw new NullPointerException;
        if (poolSize() < getCorePoolSize())
        {
            if (addWorker(command, true))
                return;
        }
        if (isRunning() && workQueue.offer(command))
        {
            if (!isRunning() && remove(command))
                reject(command);
            else if (poolSize() == 0)
                addWorker(null, false);
        }
        else if (!addWorker(command, false))
            reject(command);
    }

    /// Start an orderly shutdown: queued tasks still run, new ones are rejected.
    override void shutdown()
    {
        mainLock.lock();
        {
            scope (exit)
                mainLock.unlock();
            if (runState < SHUTDOWN)
                runState = SHUTDOWN;
            interruptIdleWorkersLocked(false);
            onShutdown();
        }
        tryTerminate();
    }

    /// Stop: interrupt every worker and return the tasks that never started.
    override List!Runnable shutdownNow()
    {
        auto tasks = new ArrayList!Runnable();
        mainLock.lock();
        {
            scope (exit)
                mainLock.unlock();
            if (runState < STOP)
                runState = STOP;
            foreach (w; workers)
                w.interruptIfStarted();
            drainQueue(tasks);
        }
        tryTerminate();
        return tasks;
    }

    override bool isShutdown()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return runState >= SHUTDOWN;
    }

    /// Whether the pool is shutting down but has not terminated.
    bool isTerminating()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return runState >= SHUTDOWN && runState < TERMINATED;
    }

    override bool isTerminated()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return runState == TERMINATED;
    }

    /// Wait up to `timeout` of `unit` for termination; on success join every worker thread. An interrupt of the
    /// caller throws `InterruptedException`.
    override bool awaitTermination(long timeout, TimeUnit unit)
    {
        long nanos = toNanos(unit, timeout);
        Thread[] threads;
        mainLock.lock();
        {
            scope (exit)
                mainLock.unlock();
            while (runState < TERMINATED)
            {
                if (nanos <= 0)
                    return false;
                nanos = termination.awaitNanos(nanos);
            }
            threads = retired;
            retired = null;
        }
        joinAll(threads);
        return true;
    }

    /// Java 21's `close`: shut down, wait for termination (joining the workers), restore an interrupt.
    override void close()
    {
        closeService(this);
    }

    // ---- configuration ----

    /// Set the factory for new threads; `NullPointerException` for null.
    void setThreadFactory(ThreadFactory threadFactory)
    {
        if (threadFactory is null)
            throw new NullPointerException;
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        this.threadFactory = threadFactory;
    }

    /// The factory for new threads.
    ThreadFactory getThreadFactory()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return threadFactory;
    }

    /// Set the handler for unexecutable tasks; `NullPointerException` for null.
    void setRejectedExecutionHandler(RejectedExecutionHandler handler)
    {
        if (handler is null)
            throw new NullPointerException;
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        this.handler = handler;
    }

    /// The handler for unexecutable tasks.
    RejectedExecutionHandler getRejectedExecutionHandler()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return handler;
    }

    /// Set the core size; excess idle threads end when next idle, and queued tasks get new threads.
    /// `IllegalArgumentException` when negative or above the maximum.
    void setCorePoolSize(int corePoolSize)
    {
        int k;
        mainLock.lock();
        {
            scope (exit)
                mainLock.unlock();
            if (corePoolSize < 0 || maximumPoolSize < corePoolSize)
                throw new IllegalArgumentException;
            const delta = corePoolSize - this.corePoolSize;
            this.corePoolSize = corePoolSize;
            if (workerCount > corePoolSize)
                interruptIdleWorkersLocked(false);
            else if (delta > 0)
            {
                const queued = workQueue.size();
                k = delta < queued ? delta : queued;
            }
        }
        while (k-- > 0 && addWorker(null, true))
        {
            if (workQueue.isEmpty())
                break;
        }
    }

    /// The core size.
    int getCorePoolSize()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return corePoolSize;
    }

    /// Start one idle core thread; false when all core threads are running.
    bool prestartCoreThread()
    {
        return poolSize() < getCorePoolSize() && addWorker(null, true);
    }

    /// Start every core thread; the number started.
    int prestartAllCoreThreads()
    {
        int n;
        while (addWorker(null, true))
            ++n;
        return n;
    }

    /// Whether core threads time out like the others.
    bool allowsCoreThreadTimeOut()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return allowCoreTimeOut;
    }

    /// Let core threads time out when idle for the keep-alive time. `IllegalArgumentException` when the keep-alive
    /// time is zero.
    void allowCoreThreadTimeOut(bool value)
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        if (value && keepAliveNanos <= 0)
            throw new IllegalArgumentException("Core threads must have nonzero keep alive times");
        if (value != allowCoreTimeOut)
        {
            allowCoreTimeOut = value;
            if (value)
                interruptIdleWorkersLocked(false);
        }
    }

    /// Set the maximum size. `IllegalArgumentException` when not positive or below the core size.
    void setMaximumPoolSize(int maximumPoolSize)
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        if (maximumPoolSize <= 0 || maximumPoolSize < corePoolSize)
            throw new IllegalArgumentException;
        this.maximumPoolSize = maximumPoolSize;
        if (workerCount > maximumPoolSize)
            interruptIdleWorkersLocked(false);
    }

    /// The maximum size.
    int getMaximumPoolSize()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return maximumPoolSize;
    }

    /// Set how long a thread above the core size (or any thread with core time-out) may stay idle.
    /// `IllegalArgumentException` when negative, or zero while core threads time out.
    void setKeepAliveTime(long time, TimeUnit unit)
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        if (time < 0)
            throw new IllegalArgumentException;
        if (time == 0 && allowCoreTimeOut)
            throw new IllegalArgumentException("Core threads must have nonzero keep alive times");
        const nanos = toNanos(unit, time);
        const shorter = nanos < keepAliveNanos;
        keepAliveNanos = nanos;
        if (shorter)
            interruptIdleWorkersLocked(false);
    }

    /// The keep-alive time in `unit`.
    long getKeepAliveTime(TimeUnit unit)
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return convert(unit, keepAliveNanos, TimeUnit.NANOSECONDS);
    }

    // ---- queue and statistics ----

    /// The work queue (for monitoring and debugging).
    BlockingQueue!Runnable getQueue()
    {
        return workQueue;
    }

    /// Remove `task` from the queue if it has not started.
    bool remove(Runnable task)
    {
        const removed = elements(workQueue).remove(task);
        tryTerminate();
        return removed;
    }

    /// Remove cancelled scheduled tasks from the queue. Only the pool's own queues know which commands are
    /// cancelled futures (D has no erased `Future` view), so a caller-supplied queue is left unchanged.
    void purge()
    {
        import flint.java.util.concurrent.internal.poolqueues : DelayedTaskQueue;

        if (auto delayed = cast(DelayedTaskQueue) workQueue)
            delayed.purge();
        tryTerminate();
    }

    /// The current number of threads.
    int getPoolSize()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        // Java reports zero once TIDYING, though workers may still be exiting.
        return runState >= TIDYING ? 0 : cast(int) workers.length;
    }

    /// The approximate number of threads running a task.
    int getActiveCount()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        int n;
        foreach (w; workers)
            if (w.running)
                ++n;
        return n;
    }

    /// The largest number of threads the pool has had at once.
    int getLargestPoolSize()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return largestPoolSize;
    }

    /// The approximate number of tasks ever scheduled: completed, running and queued.
    long getTaskCount()
    {
        long n;
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            n = completedTaskCount;
            foreach (w; workers)
            {
                n += w.completedTasks;
                if (w.running)
                    ++n;
            }
        }
        return n + workQueue.size();
    }

    /// The approximate number of tasks that have completed.
    long getCompletedTaskCount()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        long n = completedTaskCount;
        foreach (w; workers)
            n += w.completedTasks;
        return n;
    }

    // ---- hooks ----

    /// Called on the worker thread `t` before it runs `r`.
    protected void beforeExecute(Thread t, Runnable r)
    {
    }

    /// Called after `r` ran; `t` is the exception that ended it, or null.
    protected void afterExecute(Runnable r, Throwable t)
    {
    }

    /// Called once the pool has terminated.
    protected void terminated()
    {
    }

    /// Called by `shutdown` with `mainLock` held (Java's package-private hook, protected here because D package methods are not virtual; `ScheduledThreadPoolExecutor`
    /// cancels delayed tasks here).
    protected void onShutdown()
    {
    }

    // ---- rejection policies ----

    /// Runs the rejected task on the calling thread unless the pool is shut down.
    static class CallerRunsPolicy : RejectedExecutionHandler
    {
        this() pure nothrow @nogc
        {
        }

        override void rejectedExecution(Runnable r, ThreadPoolExecutor e)
        {
            if (!e.isShutdown())
                r.run();
        }
    }

    /// Throws `RejectedExecutionException`.
    static class AbortPolicy : RejectedExecutionHandler
    {
        this() pure nothrow @nogc
        {
        }

        override void rejectedExecution(Runnable r, ThreadPoolExecutor e)
        {
            throw new RejectedExecutionException("Task " ~ typeid(cast(Object) r).name ~ " rejected from " ~ typeid(e)
                    .name);
        }
    }

    /// Silently discards the rejected task.
    static class DiscardPolicy : RejectedExecutionHandler
    {
        this() pure nothrow @nogc
        {
        }

        override void rejectedExecution(Runnable r, ThreadPoolExecutor e)
        {
        }
    }

    /// Discards the oldest queued task and retries, unless the pool is shut down.
    static class DiscardOldestPolicy : RejectedExecutionHandler
    {
        this() pure nothrow @nogc
        {
        }

        override void rejectedExecution(Runnable r, ThreadPoolExecutor e)
        {
            if (!e.isShutdown())
            {
                elements(e.getQueue()).poll();
                e.execute(r);
            }
        }
    }

    // ---- the worker engine ----

    /// One pool thread and the task it was created for.
    private static final class Worker : Runnable
    {
        ThreadPoolExecutor pool;
        Thread thread;
        Runnable firstTask;
        long completedTasks;
        bool running; // guarded by mainLock
        bool started; // guarded by mainLock

        this(ThreadPoolExecutor pool, Runnable firstTask) pure nothrow @nogc
        {
            this.pool = pool;
            this.firstTask = firstTask;
        }

        override void run()
        {
            pool.runWorker(this);
        }

        void interruptIfStarted()
        {
            if (started && thread !is null && !thread.isInterrupted())
                thread.interrupt();
        }
    }

    package(flint.java.util.concurrent) final bool isRunning()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return runState == RUNNING;
    }

    package(flint.java.util.concurrent) final int poolSize()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return workerCount;
    }

    package(flint.java.util.concurrent) final void reject(Runnable command)
    {
        getRejectedExecutionHandler().rejectedExecution(command, this);
    }

    /// Java's `ensurePrestart`: a core thread, or one thread when the core size is zero.
    package(flint.java.util.concurrent) final void ensurePrestart()
    {
        int wc, core;
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            wc = workerCount;
            core = corePoolSize;
        }
        if (wc < core)
            addWorker(null, true);
        else if (wc == 0)
            addWorker(null, false);
    }

    // Java's addWorker: reserve a slot under the lock, create the thread outside it, then publish and start.
    package(flint.java.util.concurrent) final bool addWorker(Runnable firstTask, bool core)
    {
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            if (runState >= SHUTDOWN && (runState >= STOP || firstTask !is null || workQueue.isEmpty()))
                return false;
            if (workerCount >= ((core ? corePoolSize : maximumPoolSize) & countMask))
                return false;
            ++workerCount;
            pruneRetiredLocked();
        }
        auto w = new Worker(this, firstTask);
        bool started;
        scope (exit)
        {
            if (!started)
                addWorkerFailed(w);
        }
        auto t = getThreadFactory().newThread(w);
        if (t is null)
            return false;
        w.thread = t;
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            if (runState >= STOP || (runState >= SHUTDOWN && firstTask !is null))
                return false;
            if (t.getState() != Thread.State.NEW)
                throw new IllegalStateException("thread already started");
            workers ~= w;
            if (workers.length > largestPoolSize)
                largestPoolSize = cast(int) workers.length;
            w.started = true;
        }
        scope (failure)
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            w.started = false;
        }
        t.start();
        started = true;
        return true;
    }

    private void addWorkerFailed(Worker w)
    {
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            removeWorkerLocked(w);
            --workerCount;
        }
        tryTerminate();
    }

    private void runWorker(Worker w)
    {
        auto task = w.firstTask;
        w.firstTask = null;
        bool completedAbruptly = true;
        scope (exit)
            processWorkerExit(w, completedAbruptly);
        while (task !is null || (task = getTask()) !is null)
        {
            bool stopping;
            {
                mainLock.lock();
                scope (exit)
                    mainLock.unlock();
                w.running = true;
                stopping = runState >= STOP;
            }
            // A stopping pool keeps the thread interrupted; otherwise clear an interrupt meant for an idle worker,
            // then look again in case shutdownNow raced with the clear.
            if (!stopping)
            {
                Thread.interrupted();
                mainLock.lock();
                stopping = runState >= STOP;
                mainLock.unlock();
            }
            if (stopping && !w.thread.isInterrupted())
                w.thread.interrupt();
            scope (exit)
            {
                task = null;
                mainLock.lock();
                ++w.completedTasks;
                w.running = false;
                mainLock.unlock();
            }
            beforeExecute(w.thread, task);
            try
                task.run();
            catch (Exception failure)
            {
                afterExecute(task, failure);
                throw failure;
            }
            afterExecute(task, null);
        }
        completedAbruptly = false;
    }

    // Java's getTask: the next task, or null when this worker must exit (the count is then already decremented).
    private Runnable getTask()
    {
        bool timedOut;
        for (;;)
        {
            bool timed;
            long keepAlive;
            {
                mainLock.lock();
                scope (exit)
                    mainLock.unlock();
                if (runState >= SHUTDOWN && (runState >= STOP || workQueue.isEmpty()))
                {
                    --workerCount;
                    return null;
                }
                timed = allowCoreTimeOut || workerCount > corePoolSize;
                if ((workerCount > maximumPoolSize || (timed && timedOut)) && (workerCount > 1 || workQueue.isEmpty()))
                {
                    --workerCount;
                    return null;
                }
                keepAlive = keepAliveNanos;
            }
            try
            {
                auto r = timed ? workQueue.poll(keepAlive, TimeUnit.NANOSECONDS) : workQueue.take();
                if (r !is null)
                    return r;
                timedOut = true;
            }
            catch (InterruptedException)
                timedOut = false;
        }
    }

    private void processWorkerExit(Worker w, bool completedAbruptly)
    {
        int state, min;
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            if (completedAbruptly)
                --workerCount;
            completedTaskCount += w.completedTasks;
            removeWorkerLocked(w);
            retired ~= w.thread;
        }
        tryTerminate();
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            state = runState;
            if (state >= STOP)
                return;
            if (!completedAbruptly)
            {
                min = allowCoreTimeOut ? 0 : corePoolSize;
                if (min == 0 && !workQueue.isEmpty())
                    min = 1;
                if (workerCount >= min)
                    return;
            }
        }
        addWorker(null, false);
    }

    // Java's tryTerminate: terminate once shut down with no work and no workers; otherwise pass the shutdown on to
    // one idle worker.
    package(flint.java.util.concurrent) final void tryTerminate()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        if (runState == RUNNING || runState >= TIDYING || (runState == SHUTDOWN && !workQueue.isEmpty()))
            return;
        if (workerCount != 0)
        {
            interruptIdleWorkersLocked(true);
            return;
        }
        runState = TIDYING;
        scope (exit)
        {
            runState = TERMINATED;
            termination.signalAll();
        }
        terminated();
    }

    // Interrupt workers that are waiting for a task (the first one only, when `onlyOne`). Called with mainLock.
    private void interruptIdleWorkersLocked(bool onlyOne)
    {
        foreach (w; workers)
        {
            if (w.started && !w.running && w.thread !is null && !w.thread.isInterrupted())
                w.thread.interrupt();
            if (onlyOne)
                break;
        }
    }

    private void removeWorkerLocked(Worker w)
    {
        foreach (i, candidate; workers)
        {
            if (candidate is w)
            {
                workers[i] = workers[$ - 1];
                workers[$ - 1] = null;
                workers = workers[0 .. $ - 1];
                return;
            }
        }
    }

    // Forget retired threads that have finished, so the list stays as long as the threads still exiting.
    private void pruneRetiredLocked()
    {
        size_t kept;
        foreach (t; retired)
            if (t.isAlive())
                retired[kept++] = t;
        retired[kept .. $] = null;
        retired = retired[0 .. kept];
    }

    // Java's drainQueue: everything the queue gives up, including what drainTo leaves behind.
    private void drainQueue(ArrayList!Runnable tasks)
    {
        workQueue.drainTo(tasks);
        if (!workQueue.isEmpty())
        {
            foreach (r; workQueue.toArray())
                if (elements(workQueue).remove(r))
                    tasks.add(r);
        }
    }

    private static void joinAll(Thread[] threads)
    {
        bool interrupted;
        foreach (t; threads)
        {
            while (t.isAlive())
            {
                try
                    t.join();
                catch (InterruptedException)
                    interrupted = true;
            }
        }
        if (interrupted)
            Thread.currentThread().interrupt();
    }

    // The queue's `Queue`/`Collection` view: the generated BlockingQueue declares `remove(Any)` and
    // `poll(long, TimeUnit)`, which hide the inherited `remove(E)` and `poll()` overloads in D.
    private static Queue!Runnable elements(BlockingQueue!Runnable queue) pure nothrow @nogc
    {
        return queue;
    }

    private static ThreadFactory defaultFactory()
    {
        import flint.java.util.concurrent.internal.delegatedexecutors : DefaultThreadFactory;

        return new DefaultThreadFactory();
    }
}
