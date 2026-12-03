// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `java.util.concurrent.ScheduledThreadPoolExecutor`, written for Flint from the Java SE 21 specification over
`ThreadPoolExecutor` and a deadline-ordered work queue (the porter refuses OpenJDK's class: its base was not mapped
and `ScheduledFutureTask`/`DelayedWorkQueue` are R13-pending nested classes).

The pool runs `corePoolSize` real threads that take commands from the queue when their deadline arrives. The
`schedule` forms are `ScheduledExecutorService`'s own templates, which build the future and reach this pool through
`enqueueScheduled`/`enqueuePeriodic`; a periodic task comes back through `reschedule` after each run. The shutdown
policies behave as Java's: delayed one-shot tasks still run after `shutdown` unless
`setExecuteExistingDelayedTasksAfterShutdownPolicy(false)`, and periodic tasks stop unless
`setContinueExistingPeriodicTasksAfterShutdownPolicy(true)`. `setRemoveOnCancelPolicy(true)` drops cancelled
tasks from the queue whenever a task is scheduled, not at the moment of cancellation.
+/
module flint.java.util.concurrent.scheduledthreadpoolexecutor;

import flint.conc.parklock : monotonicNow;
import flint.java.lang.runnable : Runnable;
import flint.java.util.list : List;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.abstractexecutorservice : AbstractExecutorService;
import flint.java.util.concurrent.blockingqueue : BlockingQueue;
import flint.java.util.concurrent.future : Future;
import flint.java.util.concurrent.internal.periodictask : PeriodicControl, PeriodicHost;
import flint.java.util.concurrent.internal.poolqueues : DelayedEntry, DelayedTaskQueue;
import flint.java.util.concurrent.rejectedexecutionhandler : RejectedExecutionHandler;
import flint.java.util.concurrent.scheduledexecutorservice : ScheduledExecutorService;
import flint.java.util.concurrent.threadfactory : ThreadFactory;
import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;

@safe:

/// Java's `ScheduledThreadPoolExecutor`.
class ScheduledThreadPoolExecutor : ThreadPoolExecutor, ScheduledExecutorService, PeriodicHost
{
    // Java's DEFAULT_KEEPALIVE_MILLIS for threads above the core size.
    private enum long defaultKeepAliveMillis = 10;

    private DelayedTaskQueue delayed;
    private bool continueExistingPeriodicTasksAfterShutdown;
    private bool executeExistingDelayedTasksAfterShutdown = true;
    private bool removeOnCancel;

    /// Java's `submit` forms: the generic ones from `ThreadPoolExecutor` beside the `submit(Runnable)` override.
    alias submit = ThreadPoolExecutor.submit;

    /// A pool of `corePoolSize` threads (`IllegalArgumentException` when negative).
    this(int corePoolSize)
    {
        this(corePoolSize, null, null, false, false);
    }

    /// A pool whose threads come from `threadFactory` (`NullPointerException` for null).
    this(int corePoolSize, ThreadFactory threadFactory)
    {
        this(corePoolSize, threadFactory, null, true, false);
    }

    /// A pool that hands rejected tasks to `handler` (`NullPointerException` for null).
    this(int corePoolSize, RejectedExecutionHandler handler)
    {
        this(corePoolSize, null, handler, false, true);
    }

    /// A pool with both (`NullPointerException` for a null argument).
    this(int corePoolSize, ThreadFactory threadFactory, RejectedExecutionHandler handler)
    {
        this(corePoolSize, threadFactory, handler, true, true);
    }

    // `given*`: whether the caller passed the argument (a passed null is a NullPointerException, as in Java).
    private this(int corePoolSize, ThreadFactory threadFactory, RejectedExecutionHandler handler, bool givenFactory,
            bool givenHandler)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.util.concurrent.internal.delegatedexecutors : DefaultThreadFactory;

        if ((givenFactory && threadFactory is null) || (givenHandler && handler is null))
            throw new NullPointerException;
        auto queue = new DelayedTaskQueue();
        super(corePoolSize, int.max, defaultKeepAliveMillis, TimeUnit.MILLISECONDS, queue,
                threadFactory !is null ? threadFactory : new DefaultThreadFactory(),
                handler !is null ? handler : new ThreadPoolExecutor.AbortPolicy());
        delayed = queue;
    }

    /// Run `command` with no delay, as `schedule(command, 0, NANOSECONDS)`.
    override void execute(Runnable command)
    {
        ScheduledExecutorService self = this;
        self.schedule(command, 0, TimeUnit.NANOSECONDS);
    }

    /// Run `task` with no delay; the future completes with null.
    override Future!Object submit(Runnable task)
    {
        ScheduledExecutorService self = this;
        return self.schedule(task, 0, TimeUnit.NANOSECONDS);
    }

    override void enqueueScheduled(Runnable command, long deadlineNanos, bool delegate() @safe nothrow cancel,
            bool delegate() @safe nothrow cancelled)
    {
        delayedExecute(DelayedEntry(command, deadlineNanos, 0, false, cancel, cancelled));
    }

    override void enqueuePeriodic(PeriodicControl task, long initialNanos, long periodNanos, bool fixedRate,
            bool delegate() @safe nothrow cancel, bool delegate() @safe nothrow stopped)
    {
        task.attach(this, periodNanos, fixedRate);
        delayedExecute(DelayedEntry(task, initialNanos, 0, true, cancel, stopped));
    }

    /// Java's `reExecutePeriodic`: queue the next run of a periodic task, or cancel it when the pool may no longer
    /// run it.
    override void reschedule(PeriodicControl task)
    {
        const next = task.fixedRate ? saturatingAdd(task.dueNanos, task.periodNanos)
            : saturatingAdd(monotonicNow(), task.periodNanos);
        task.setDue(next);
        auto entry = DelayedEntry(task, next, 0, true, &task.cancelNow, &task.isDoneNow);
        if (canRunInCurrentRunState(entry))
        {
            delayed.schedule(entry);
            if (canRunInCurrentRunState(entry) || !delayed.remove(task))
            {
                ensurePrestart();
                return;
            }
        }
        task.cancelNow();
    }

    /// Whether periodic tasks keep running after `shutdown` (false by default).
    void setContinueExistingPeriodicTasksAfterShutdownPolicy(bool value)
    {
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            continueExistingPeriodicTasksAfterShutdown = value;
            if (value || runState < SHUTDOWN)
                return;
            onShutdown();
        }
        tryTerminate();
    }

    /// ditto
    bool getContinueExistingPeriodicTasksAfterShutdownPolicy()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return continueExistingPeriodicTasksAfterShutdown;
    }

    /// Whether delayed one-shot tasks still run after `shutdown` (true by default).
    void setExecuteExistingDelayedTasksAfterShutdownPolicy(bool value)
    {
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            executeExistingDelayedTasksAfterShutdown = value;
            if (value || runState < SHUTDOWN)
                return;
            onShutdown();
        }
        tryTerminate();
    }

    /// ditto
    bool getExecuteExistingDelayedTasksAfterShutdownPolicy()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return executeExistingDelayedTasksAfterShutdown;
    }

    /// Whether cancelled tasks leave the queue (false by default; see the module note).
    void setRemoveOnCancelPolicy(bool value)
    {
        {
            mainLock.lock();
            scope (exit)
                mainLock.unlock();
            removeOnCancel = value;
        }
        delayed.setRemoveCancelled(value);
    }

    /// ditto
    bool getRemoveOnCancelPolicy()
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        return removeOnCancel;
    }

    /// Start an orderly shutdown under the shutdown policies.
    override void shutdown()
    {
        super.shutdown();
    }

    /// Stop at once and return the tasks that never ran.
    override List!Runnable shutdownNow()
    {
        return super.shutdownNow();
    }

    /// The task queue: the scheduled commands in deadline order.
    override BlockingQueue!Runnable getQueue()
    {
        return super.getQueue();
    }

    // Java's onShutdown: drop the tasks the shutdown policies no longer run. Called with mainLock held.
    protected override void onShutdown()
    {
        const keepDelayed = executeExistingDelayedTasksAfterShutdown;
        const keepPeriodic = continueExistingPeriodicTasksAfterShutdown;
        const now = monotonicNow();
        delayed.cancelWhere((ref const DelayedEntry e) => (e.periodic ? !keepPeriodic
                : (!keepDelayed && e.deadline > now)) || (e.cancelled !is null && e.cancelled()));
    }

    private void delayedExecute(DelayedEntry entry)
    {
        if (isShutdown())
        {
            reject(entry.command);
            return;
        }
        delayed.schedule(entry);
        if (!canRunInCurrentRunState(entry) && delayed.remove(entry.command))
        {
            if (entry.cancel !is null)
                entry.cancel();
        }
        else
            ensurePrestart();
    }

    private bool canRunInCurrentRunState(ref const DelayedEntry entry)
    {
        mainLock.lock();
        scope (exit)
            mainLock.unlock();
        if (runState == RUNNING)
            return true;
        if (runState >= STOP)
            return false;
        return entry.periodic ? continueExistingPeriodicTasksAfterShutdown
            : executeExistingDelayedTasksAfterShutdown || entry.deadline <= monotonicNow();
    }

    private static long saturatingAdd(long value, long delta) pure nothrow @nogc
    {
        const sum = value + delta;
        if (delta > 0 && sum < value)
            return long.max;
        if (delta < 0 && sum > value)
            return long.min;
        return sum;
    }
}
