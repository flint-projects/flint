// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent.ThreadPoolExecutor, its rejection
// policies and Executors' thread-pool factories.
module flint.java.util.concurrent.thread_pool_executor_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.thread : Thread;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.blockingqueue : BlockingQueue;
import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.executionexception : ExecutionException;
import flint.java.util.concurrent.executors : Executors;
import flint.java.util.concurrent.executorservice : ExecutorService;
import flint.java.util.concurrent.future : Future;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import flint.java.util.concurrent.rejectedexecutionhandler : RejectedExecutionHandler;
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

package final class Task : Runnable
{
    private void delegate() @safe body_;

    this(void delegate() @safe body_)
    {
        this.body_ = body_;
    }

    override void run()
    {
        body_();
    }
}

package final class Value(T) : Callable!T
{
    private T delegate() @safe body_;

    this(T delegate() @safe body_)
    {
        this.body_ = body_;
    }

    override T call()
    {
        return body_();
    }
}

/// A gate a task waits on until the test opens it.
package final class Gate
{
    private shared bool open_;

    void open()
    {
        atomicStore(open_, true);
    }

    void pass()
    {
        while (!atomicLoad(open_))
            Thread.sleep(1);
    }
}

/// Poll `condition` for up to five seconds.
package bool eventually(scope bool delegate() @safe condition)
{
    foreach (_; 0 .. 5000)
    {
        if (condition())
            return true;
        Thread.sleep(1);
    }
    return condition();
}

/// A factory that remembers every thread it made.
package final class RecordingFactory : ThreadFactory
{
    Thread[] made;

    override Thread newThread(Runnable r)
    {
        auto t = new Thread(r, "recorded");
        made ~= t;
        return t;
    }
}

private ThreadPoolExecutor fixedPool(int threads, BlockingQueue!Runnable queue = null)
{
    import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;

    return new ThreadPoolExecutor(threads, threads, 0, TimeUnit.MILLISECONDS, queue is null
            ? new LinkedTaskQueue() : queue);
}

@("ThreadPoolExecutor: runs every task on its threads and terminates after shutdown")
unittest
{
    auto factory = new RecordingFactory;
    auto pool = new ThreadPoolExecutor(3, 3, 0, TimeUnit.MILLISECONDS, newQueue(), factory);
    shared int ran;
    foreach (_; 0 .. 50)
        pool.execute(new Task(() { atomicOp!"+="(ran, 1); }));
    assert(pool.getPoolSize() <= 3 && pool.getLargestPoolSize() <= 3);
    pool.shutdown();
    assert(pool.isShutdown());
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
    assert(pool.isTerminated() && !pool.isTerminating());
    assert(atomicLoad(ran) == 50 && pool.getCompletedTaskCount() == 50 && pool.getTaskCount() == 50);
    assert(factory.made.length == 3);
    // Termination joined every worker.
    foreach (t; factory.made)
        assert(!t.isAlive());
    assert(pool.getPoolSize() == 0);
}

@("ThreadPoolExecutor: rejects after shutdown with AbortPolicy and validates its arguments")
unittest
{
    import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;

    auto pool = fixedPool(1);
    pool.shutdown();
    assert(throws!RejectedExecutionException(() => pool.execute(new Task(() {}))));
    assert(throws!NullPointerException(() => pool.execute(cast(Runnable) null)));
    assert(pool.awaitTermination(1, TimeUnit.SECONDS));
    pool.close();

    assert(throws!IllegalArgumentException(() {
            new ThreadPoolExecutor(-1, 1, 0, TimeUnit.SECONDS, newQueue());
        }));
    assert(throws!IllegalArgumentException(() {
            new ThreadPoolExecutor(2, 1, 0, TimeUnit.SECONDS, newQueue());
        }));
    assert(throws!IllegalArgumentException(() {
            new ThreadPoolExecutor(0, 0, 0, TimeUnit.SECONDS, newQueue());
        }));
    assert(throws!IllegalArgumentException(() {
            new ThreadPoolExecutor(1, 1, -1, TimeUnit.SECONDS, newQueue());
        }));
    assert(throws!NullPointerException(() { new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, null); }));
    assert(throws!NullPointerException(() {
            new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, newQueue(), cast(ThreadFactory) null);
        }));
    assert(throws!NullPointerException(() {
            new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, newQueue(), cast(RejectedExecutionHandler) null);
        }));

    auto configured = new ThreadPoolExecutor(1, 2, 0, TimeUnit.SECONDS, new LinkedTaskQueue(4));
    assert(throws!IllegalArgumentException(() => configured.allowCoreThreadTimeOut(true)));
    assert(throws!IllegalArgumentException(() => configured.setCorePoolSize(3)));
    assert(throws!IllegalArgumentException(() => configured.setMaximumPoolSize(0)));
    assert(throws!IllegalArgumentException(() => configured.setKeepAliveTime(-1, TimeUnit.SECONDS)));
    configured.setKeepAliveTime(2, TimeUnit.SECONDS);
    assert(configured.getKeepAliveTime(TimeUnit.MILLISECONDS) == 2000);
    configured.allowCoreThreadTimeOut(true);
    assert(configured.allowsCoreThreadTimeOut());
    assert(throws!IllegalArgumentException(() => configured.setKeepAliveTime(0, TimeUnit.SECONDS)));
    configured.setMaximumPoolSize(5);
    configured.setCorePoolSize(4);
    assert(configured.getMaximumPoolSize() == 5 && configured.getCorePoolSize() == 4);
    assert(configured.getQueue().remainingCapacity() == 4);
    configured.shutdown();
    assert(configured.awaitTermination(1, TimeUnit.SECONDS));
}

private BlockingQueue!Runnable newQueue(int capacity = int.max)
{
    import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;

    return new LinkedTaskQueue(capacity);
}

@("ThreadPoolExecutor: a saturated pool grows to the maximum, then applies each rejection policy")
unittest
{
    auto gate = new Gate;
    auto pool = new ThreadPoolExecutor(1, 2, 1, TimeUnit.SECONDS, newQueue(1));
    shared int ran;
    Runnable blocking() @safe
    {
        return new Task(() { gate.pass(); atomicOp!"+="(ran, 1); });
    }

    pool.execute(blocking()); // core thread
    pool.execute(blocking()); // queued
    pool.execute(blocking()); // second thread, above the core size
    assert(pool.getPoolSize() == 2 && pool.getQueue().size() == 1);
    assert(throws!RejectedExecutionException(() => pool.execute(blocking())));

    pool.setRejectedExecutionHandler(new ThreadPoolExecutor.DiscardPolicy());
    pool.execute(blocking()); // dropped

    // DiscardOldestPolicy drops the queued task and queues the new one.
    shared bool newest;
    auto oldest = pool.getQueue().peek();
    pool.setRejectedExecutionHandler(new ThreadPoolExecutor.DiscardOldestPolicy());
    pool.execute(new Task(() { atomicStore(newest, true); }));
    assert(pool.getQueue().peek() !is oldest && pool.getQueue().size() == 1);

    // CallerRunsPolicy runs the task on the calling thread.
    pool.setRejectedExecutionHandler(new ThreadPoolExecutor.CallerRunsPolicy());
    Thread runner;
    pool.execute(new Task(() { runner = Thread.currentThread(); }));
    assert(runner is Thread.currentThread());
    assert(eventually(() => pool.getActiveCount() == 2));

    gate.open();
    pool.shutdown();
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
    assert(atomicLoad(ran) == 2 && atomicLoad(newest));
    // After shutdown CallerRunsPolicy discards.
    shared bool late;
    pool.execute(new Task(() { atomicStore(late, true); }));
    assert(!atomicLoad(late));
}

@("ThreadPoolExecutor: shutdownNow interrupts running tasks and returns the queued ones")
unittest
{
    auto pool = fixedPool(1);
    shared bool started, interrupted;
    pool.execute(new Task(() {
            atomicStore(started, true);
            try
                Thread.sleep(10_000);
            catch (InterruptedException)
                atomicStore(interrupted, true);
        }));
    auto queued = new Task(() {});
    pool.execute(queued);
    assert(eventually(() => atomicLoad(started)));
    auto never = pool.shutdownNow();
    assert(never.size() == 1 && never.get(0) is queued);
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
    assert(atomicLoad(interrupted));
    assert(pool.shutdownNow().size() == 0);
}

@("ThreadPoolExecutor: hooks run around each task and at termination; a throwing task replaces its worker")
unittest
{
    final class Hooked : ThreadPoolExecutor
    {
        shared int before, after, failures;
        shared bool done;

        this()
        {
            super(1, 1, 0, TimeUnit.MILLISECONDS, newQueue());
        }

        protected override void beforeExecute(Thread t, Runnable r)
        {
            assert(t is Thread.currentThread());
            atomicOp!"+="(before, 1);
        }

        protected override void afterExecute(Runnable r, Throwable t)
        {
            atomicOp!"+="(after, 1);
            if (t !is null)
                atomicOp!"+="(failures, 1);
        }

        protected override void terminated()
        {
            atomicStore(done, true);
        }
    }

    auto pool = new Hooked;
    pool.execute(new Task(() { throw new RuntimeException("boom"); }));
    shared bool ranAfter;
    pool.execute(new Task(() { atomicStore(ranAfter, true); }));
    assert(eventually(() => atomicLoad(ranAfter)));
    pool.shutdown();
    assert(pool.awaitTermination(5, TimeUnit.SECONDS));
    assert(atomicLoad(pool.before) == 2 && atomicLoad(pool.after) == 2 && atomicLoad(pool.failures) == 1);
    assert(atomicLoad(pool.done) && pool.getCompletedTaskCount() == 2);
}

@("ThreadPoolExecutor: idle threads above the core size time out; prestart starts core threads")
unittest
{
    import flint.java.util.concurrent.internal.poolqueues : HandoffTaskQueue;

    auto pool = new ThreadPoolExecutor(1, 4, 20, TimeUnit.MILLISECONDS, new HandoffTaskQueue());
    assert(pool.prestartCoreThread() && !pool.prestartCoreThread());
    assert(pool.getPoolSize() == 1);
    auto gate = new Gate;
    foreach (_; 0 .. 3)
        pool.execute(new Task(() => gate.pass()));
    assert(pool.getPoolSize() >= 3);
    gate.open();
    assert(eventually(() => pool.getPoolSize() == 1));
    pool.allowCoreThreadTimeOut(true);
    assert(eventually(() => pool.getPoolSize() == 0));
    assert(pool.prestartAllCoreThreads() == 1);
    pool.close();
    assert(pool.isTerminated());
}

@("ThreadPoolExecutor: remove takes a queued task back")
unittest
{
    auto gate = new Gate;
    auto pool = fixedPool(1);
    pool.execute(new Task(() => gate.pass()));
    shared bool ran;
    auto queued = new Task(() { atomicStore(ran, true); });
    pool.execute(queued);
    assert(pool.remove(queued) && !pool.remove(queued));
    gate.open();
    pool.close();
    assert(!atomicLoad(ran));
}

@("Executors: fixed, single and cached pools run submitted work through ExecutorService")
unittest
{
    ExecutorService fixed = Executors.newFixedThreadPool(2);
    auto future = fixed.submit(new Value!int(() => 6 * 7));
    assert(future.get() == 42);
    auto failing = fixed.submit(new Value!int(delegate int() { throw new RuntimeException("no"); }));
    assert(throws!ExecutionException(() { failing.get(); }));
    auto tasks = new ArrayList!(Callable!int)();
    foreach (i; 0 .. 5)
        tasks.add(new Value!int(() => 1));
    auto all = fixed.invokeAll(tasks);
    int sum;
    foreach (i; 0 .. all.size())
        sum += all.get(i).get();
    assert(sum == 5);
    assert(fixed.invokeAny(tasks) == 1);
    assert(cast(ThreadPoolExecutor) fixed !is null);
    fixed.close();
    assert(fixed.isTerminated());

    ExecutorService single = Executors.newSingleThreadExecutor();
    assert(cast(ThreadPoolExecutor) single is null); // not reconfigurable
    Thread first, second;
    single.submit(new Task(() { first = Thread.currentThread(); })).get();
    single.submit(new Task(() { second = Thread.currentThread(); })).get();
    assert(first is second && first !is Thread.currentThread());
    single.shutdown();
    assert(single.awaitTermination(5, TimeUnit.SECONDS));

    ExecutorService cached = Executors.newCachedThreadPool();
    auto gate = new Gate;
    shared int ran;
    foreach (_; 0 .. 4)
        cached.execute(new Task(() { gate.pass(); atomicOp!"+="(ran, 1); }));
    // A hand-off queue never holds a task: every blocked task got its own thread.
    assert((cast(ThreadPoolExecutor) cached).getPoolSize() == 4);
    gate.open();
    cached.close();
    assert(atomicLoad(ran) == 4);
}

@("Executors: unconfigurable wrappers, callable adapters and the default thread factory")
unittest
{
    assert(throws!NullPointerException(() { Executors.unconfigurableExecutorService(null); }));
    auto pool = Executors.newFixedThreadPool(1);
    auto wrapped = Executors.unconfigurableExecutorService(pool);
    assert(cast(ThreadPoolExecutor) wrapped is null);
    assert(wrapped.submit(Executors.callable(new Task(() {}), "done")).get() == "done");
    assert(wrapped.submit(Executors.callable(new Task(() {}))).get().isNull());
    wrapped.shutdown();
    assert(pool.isShutdown() && wrapped.awaitTermination(5, TimeUnit.SECONDS));

    auto factory = Executors.defaultThreadFactory();
    auto t1 = factory.newThread(new Task(() {}));
    auto t2 = factory.newThread(new Task(() {}));
    const prefix = t1.getName()[0 .. $ - 1];
    assert(prefix.length > 12 && prefix[0 .. 5] == "pool-" && prefix[$ - 8 .. $] == "-thread-");
    assert(t1.getName() == prefix ~ "1" && t2.getName() == prefix ~ "2");
    assert(t1.getState() == Thread.State.NEW);
    assert(Executors.defaultThreadFactory().newThread(new Task(() {})).getName()[0 .. prefix.length] != prefix);
}
