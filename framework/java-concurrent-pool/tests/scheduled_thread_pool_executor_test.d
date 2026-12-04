// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent.ScheduledThreadPoolExecutor and
// Executors' scheduled factories.
module flint.java.util.concurrent.scheduled_thread_pool_executor_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.executors : Executors;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import flint.java.util.concurrent.rejectedexecutionhandler : RejectedExecutionHandler;
import flint.java.util.concurrent.scheduledexecutorservice : ScheduledExecutorService;
import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;
import flint.java.util.concurrent.thread_pool_executor_test : eventually, RecordingFactory, Task, Value;
import flint.java.util.concurrent.threadfactory : ThreadFactory;
import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;

@safe:

private bool throws(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E)
        return true;
    return false;
}

@("ScheduledThreadPoolExecutor: delayed tasks run in deadline order on the pool's threads")
unittest
{
    auto factory = new RecordingFactory;
    auto pool = new ScheduledThreadPoolExecutor(1, factory);
    shared int order;
    shared int first, second, third;
    auto late = pool.schedule(new Task(() { atomicStore(third, atomicOp!"+="(order, 1)); }), 60,
            TimeUnit.MILLISECONDS);
    auto early = pool.schedule(new Value!int(() {
            atomicStore(first, atomicOp!"+="(order, 1));
            return 7;
        }), 10, TimeUnit.MILLISECONDS);
    pool.schedule(new Task(() { atomicStore(second, atomicOp!"+="(order, 1)); }), 30, TimeUnit.MILLISECONDS);
    assert(pool.getQueue().size() == 3);
    assert(early.get() == 7);
    late.get();
    assert(atomicLoad(first) == 1 && atomicLoad(second) == 2 && atomicLoad(third) == 3);
    // execute and submit run with no delay.
    shared bool ran;
    pool.execute(new Task(() { atomicStore(ran, true); }));
    assert(pool.submit(new Task(() {})).get() is null);
    assert(eventually(() => atomicLoad(ran)));
    pool.close();
    assert(pool.isTerminated() && factory.made.length == 1 && !factory.made[0].isAlive());
}

@("ScheduledThreadPoolExecutor: fixed-rate and fixed-delay tasks repeat until cancelled")
unittest
{
    auto pool = new ScheduledThreadPoolExecutor(2);
    shared int rate, delay;
    auto atRate = pool.scheduleAtFixedRate(new Task(() { atomicOp!"+="(rate, 1); }), 0, 5, TimeUnit.MILLISECONDS);
    auto withDelay = pool.scheduleWithFixedDelay(new Task(() { atomicOp!"+="(delay, 1); }), 1, 5,
            TimeUnit.MILLISECONDS);
    assert(eventually(() => atomicLoad(rate) >= 3 && atomicLoad(delay) >= 3));
    assert(atRate.cancel(false) && atRate.isCancelled() && atRate.isDone());
    assert(throws!CancellationException(() { atRate.get(); }));
    withDelay.cancel(false);
    const seen = atomicLoad(rate);
    Thread.sleep(30);
    assert(atomicLoad(rate) <= seen + 1);
    assert(throws!IllegalArgumentException(() {
            pool.scheduleAtFixedRate(new Task(() {}), 0, 0, TimeUnit.MILLISECONDS);
        }));
    assert(throws!NullPointerException(() {
            pool.schedule(cast(Runnable) null, 0, TimeUnit.MILLISECONDS);
        }));
    pool.shutdown();
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
}

@("ScheduledThreadPoolExecutor: shutdown runs delayed tasks, stops periodic ones, and honours the policies")
unittest
{
    auto pool = new ScheduledThreadPoolExecutor(1);
    assert(pool.getExecuteExistingDelayedTasksAfterShutdownPolicy());
    assert(!pool.getContinueExistingPeriodicTasksAfterShutdownPolicy());
    assert(!pool.getRemoveOnCancelPolicy());
    shared bool delayedRan;
    shared int periodic;
    auto delayed = pool.schedule(new Task(() { atomicStore(delayedRan, true); }), 20, TimeUnit.MILLISECONDS);
    auto repeating = pool.scheduleAtFixedRate(new Task(() { atomicOp!"+="(periodic, 1); }), 1000,
            1000, TimeUnit.MILLISECONDS);
    pool.shutdown();
    assert(throws!RejectedExecutionException(() {
            pool.schedule(new Task(() {}), 0, TimeUnit.MILLISECONDS);
        }));
    assert(repeating.isCancelled());
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
    assert(atomicLoad(delayedRan) && delayed.isDone() && atomicLoad(periodic) == 0);

    auto strict = new ScheduledThreadPoolExecutor(1);
    strict.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
    auto dropped = strict.schedule(new Task(() {}), 10, TimeUnit.SECONDS);
    strict.shutdown();
    assert(dropped.isCancelled());
    assert(strict.awaitTermination(5, TimeUnit.SECONDS));

    auto lenient = new ScheduledThreadPoolExecutor(1);
    lenient.setContinueExistingPeriodicTasksAfterShutdownPolicy(true);
    shared int ticks;
    auto ticking = lenient.scheduleWithFixedDelay(new Task(() { atomicOp!"+="(ticks, 1); }), 0, 2,
            TimeUnit.MILLISECONDS);
    lenient.shutdown();
    const before = atomicLoad(ticks);
    assert(eventually(() => atomicLoad(ticks) > before + 2));
    assert(!lenient.isTerminated());
    lenient.setContinueExistingPeriodicTasksAfterShutdownPolicy(false);
    // A queued run is cancelled at once; a run in progress is cancelled when it would be queued again.
    assert(eventually(() => ticking.isCancelled()));
    assert(lenient.awaitTermination(5, TimeUnit.SECONDS));
}

@("ScheduledThreadPoolExecutor: shutdownNow returns the waiting tasks; removeOnCancel purges cancelled ones")
unittest
{
    auto pool = new ScheduledThreadPoolExecutor(1);
    pool.setRemoveOnCancelPolicy(true);
    assert(pool.getRemoveOnCancelPolicy());
    auto cancelled = pool.schedule(new Task(() {}), 10, TimeUnit.SECONDS);
    cancelled.cancel(false);
    pool.schedule(new Task(() {}), 10, TimeUnit.SECONDS);
    assert(pool.getQueue().size() == 1);
    auto waiting = pool.shutdownNow();
    assert(waiting.size() == 1);
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));

    assert(throws!IllegalArgumentException(() { new ScheduledThreadPoolExecutor(-1); }));
    assert(throws!NullPointerException(() {
            new ScheduledThreadPoolExecutor(1, cast(ThreadFactory) null);
        }));
    assert(throws!NullPointerException(() {
            new ScheduledThreadPoolExecutor(1, cast(RejectedExecutionHandler) null);
        }));
}

@("Executors: scheduled factories and the unconfigurable scheduled wrapper")
unittest
{
    ScheduledExecutorService single = Executors.newSingleThreadScheduledExecutor();
    assert(cast(ScheduledThreadPoolExecutor) single is null);
    assert(single.schedule(new Value!string(() => "later"), 5, TimeUnit.MILLISECONDS).get() == "later");
    single.shutdown();
    assert(single.awaitTermination(5, TimeUnit.SECONDS));

    ScheduledExecutorService pool = Executors.newScheduledThreadPool(2);
    assert(cast(ScheduledThreadPoolExecutor) pool !is null);
    auto wrapped = Executors.unconfigurableScheduledExecutorService(pool);
    assert(cast(ThreadPoolExecutor) wrapped is null);
    assert(wrapped.schedule(new Value!int(() => 3), 1, TimeUnit.MILLISECONDS).get() == 3);
    wrapped.close();
    assert(pool.isTerminated());
    assert(throws!NullPointerException(() { Executors.unconfigurableScheduledExecutorService(null); }));
}
