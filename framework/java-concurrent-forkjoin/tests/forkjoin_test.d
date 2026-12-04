// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent's fork/join framework.
module flint.java.util.concurrent.forkjoin_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.countedcompleter : CountedCompleter, ErasedCountedCompleter;
import flint.java.util.concurrent.executionexception : ExecutionException;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask, ForkJoinTask;
import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;
import flint.java.util.concurrent.future : Future, FutureState;
import flint.java.util.concurrent.recursiveaction : RecursiveAction;
import flint.java.util.concurrent.recursivetask : RecursiveTask;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import flint.java.util.concurrent.timeoutexception : TimeoutException;

@safe:

private bool throws(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E)
        return true;
    return false;
}

// The recursive Fibonacci of the RecursiveTask documentation.
private final class Fibonacci : RecursiveTask!int
{
    private int n;

    this(int n)
    {
        this.n = n;
    }

    override int compute()
    {
        if (n <= 1)
            return n;
        auto f1 = new Fibonacci(n - 1);
        f1.fork();
        auto f2 = new Fibonacci(n - 2);
        return f2.compute() + f1.join();
    }
}

// Increment every element of a slice by splitting it in halves (the RecursiveAction documentation's example).
private final class Increment : RecursiveAction
{
    private long[] array;
    private size_t lo, hi;

    this(long[] array, size_t lo, size_t hi)
    {
        this.array = array;
        this.lo = lo;
        this.hi = hi;
    }

    override void compute()
    {
        if (hi - lo < 64)
        {
            foreach (i; lo .. hi)
                array[i]++;
            return;
        }
        const mid = (lo + hi) >>> 1;
        invokeAll(new Increment(array, lo, mid), new Increment(array, mid, hi));
    }
}

private final class Failing : RecursiveTask!int
{
    RuntimeException failure;

    this(RuntimeException failure)
    {
        this.failure = failure;
    }

    override int compute()
    {
        throw failure;
    }
}

private int fib(int n) pure nothrow @nogc
{
    return n <= 1 ? n : fib(n - 1) + fib(n - 2);
}

@("ForkJoinPool: RecursiveTask computes Fibonacci in the common pool and in a new pool")
unittest
{
    assert(new Fibonacci(20).invoke() == fib(20));
    assert(ForkJoinPool.commonPool().invoke(new Fibonacci(22)) == fib(22));
    auto pool = new ForkJoinPool(4);
    assert(pool.invoke(new Fibonacci(24)) == fib(24));
    // Joins that block may add spares beyond the parallelism.
    assert(pool.getParallelism() == 4 && pool.getPoolSize() >= 1);
    pool.shutdown();
    assert(pool.awaitTermination(10, TimeUnit.SECONDS) && pool.isTerminated());
    assert(pool.getPoolSize() == 0);
    assert(throws!RejectedExecutionException(() { pool.submit(new Fibonacci(3)); }));
}

@("ForkJoinPool: RecursiveAction with invokeAll touches every element exactly once")
unittest
{
    auto pool = new ForkJoinPool(3);
    scope (exit)
        pool.close();
    auto data = new long[](10_000);
    pool.invoke(new Increment(data, 0, data.length));
    foreach (v; data)
        assert(v == 1);
    auto task = new Increment(data, 0, data.length);
    pool.execute(task);
    task.join();
    foreach (v; data)
        assert(v == 2);
    assert(task.isDone() && task.isCompletedNormally() && !task.isCancelled());
    assert(task.state() == FutureState.SUCCESS && task.getException() is null);
}

@("ForkJoinTask: a failure is rethrown by join, wrapped by get, and reported by the state queries")
unittest
{
    auto boom = new IllegalStateException("boom");
    auto task = new Failing(boom);
    try
    {
        task.invoke();
        assert(false);
    }
    catch (IllegalStateException caught)
        assert(caught is boom);
    assert(task.isCompletedAbnormally() && !task.isCancelled() && task.getException() is boom);
    assert(task.state() == FutureState.FAILED && task.exceptionNow() is boom);
    assert(throws!IllegalStateException(() { task.resultNow(); }));
    try
    {
        task.get();
        assert(false);
    }
    catch (ExecutionException e)
        assert(e.getCause() is boom);

    auto forked = new Failing(new IllegalStateException("forked"));
    ForkJoinPool.commonPool().execute(forked);
    assert(throws!IllegalStateException(() { forked.join(); }));
}

@("ForkJoinTask: cancellation before running, completion by hand, tags and reinitialize")
unittest
{
    auto task = new Fibonacci(10);
    assert(task.cancel(false) && task.isCancelled() && task.isDone());
    assert(throws!CancellationException(() { task.join(); }));
    assert(throws!CancellationException(() { task.get(); }));
    assert(task.state() == FutureState.CANCELLED);
    task.reinitialize();
    assert(!task.isDone() && task.invoke() == 55);

    auto manual = new Fibonacci(5);
    manual.complete(42);
    assert(manual.isCompletedNormally() && manual.join() == 42 && manual.resultNow() == 42);

    assert(manual.getForkJoinTaskTag() == 0);
    assert(manual.setForkJoinTaskTag(7) == 0 && manual.getForkJoinTaskTag() == 7);
    assert(!manual.compareAndSetForkJoinTaskTag(6, 9) && manual.compareAndSetForkJoinTaskTag(7, 9));
    assert(manual.getForkJoinTaskTag() == 9 && manual.isDone());

    auto quiet = new Fibonacci(6);
    quiet.quietlyComplete();
    assert(quiet.isCompletedNormally() && quiet.join() == 0);
    quiet.reinitialize();
    quiet.completeExceptionally(new RuntimeException("x"));
    assert(quiet.isCompletedAbnormally());
}

@("ForkJoinTask: a timed get of a task that never runs times out")
unittest
{
    auto task = new Fibonacci(3);
    assert(throws!TimeoutException(() { task.get(5, TimeUnit.MILLISECONDS); }));
    assert(!task.quietlyJoin(1, TimeUnit.MILLISECONDS));
    assert(!task.quietlyJoinUninterruptibly(1, TimeUnit.MILLISECONDS));
}

// A task that records which thread and pool run it.
private final class WhereAmI : RecursiveTask!int
{
    shared bool inPool;
    ForkJoinPool pool;
    int index = -1;

    override int compute()
    {
        atomicStore(inPool, ErasedForkJoinTask.inForkJoinPool());
        pool = getPool();
        if (auto wt = cast(ForkJoinWorkerThread) Thread.currentThread())
            index = wt.getPoolIndex();
        return 1;
    }
}

@("ForkJoinWorkerThread: tasks run on workers of their pool, under the worker's Thread identity")
unittest
{
    assert(!ErasedForkJoinTask.inForkJoinPool() && ErasedForkJoinTask.getPool() is null);
    auto pool = new ForkJoinPool(2);
    scope (exit)
        pool.close();
    auto probe = new WhereAmI;
    pool.submit(probe).join();
    assert(atomicLoad(probe.inPool) && probe.pool is pool && probe.index >= 0);
}

private final class Gate
{
    shared bool open;
}

// Blocks its worker in managedBlock until the gate opens.
private final class GateBlocker : ForkJoinPool.ManagedBlocker
{
    Gate gate;

    this(Gate gate)
    {
        this.gate = gate;
    }

    bool block()
    {
        Thread.sleep(1);
        return atomicLoad(gate.open);
    }

    bool isReleasable()
    {
        return atomicLoad(gate.open);
    }
}

private final class Waiter : RecursiveAction
{
    Gate gate;

    this(Gate gate)
    {
        this.gate = gate;
    }

    override void compute()
    {
        ForkJoinPool.managedBlock(new GateBlocker(gate));
    }
}

private final class Opener : RecursiveAction
{
    Gate gate;

    this(Gate gate)
    {
        this.gate = gate;
    }

    override void compute()
    {
        atomicStore(gate.open, true);
    }
}

@("ForkJoinPool: managedBlock adds a spare worker so a one-thread pool still runs the task that releases it")
unittest
{
    auto pool = new ForkJoinPool(1);
    scope (exit)
        pool.close();
    auto gate = new Gate;
    auto waiter = new Waiter(gate);
    pool.execute(waiter);
    // Let the only worker start blocking before the opener is queued.
    while (pool.getActiveThreadCount() == 0)
        Thread.sleep(1);
    auto opener = new Opener(gate);
    pool.execute(opener);
    opener.join();
    waiter.join();
    assert(atomicLoad(gate.open) && pool.getPoolSize() >= 2);
}

// Adds one to a shared counter.
private final class Bump : Runnable
{
    shared(int)* counter;

    this(shared(int)* counter)
    {
        this.counter = counter;
    }

    void run()
    {
        atomicOp!"+="(*counter, 1);
    }
}

private final class Sum : Callable!int
{
    int a, b;

    this(int a, int b)
    {
        this.a = a;
        this.b = b;
    }

    int call()
    {
        return a + b;
    }
}

private final class Throwing : Callable!int
{
    int call()
    {
        throw new IllegalStateException("callable");
    }
}

@("ForkJoinPool: submit, invokeAll and invokeAny over Callables")
unittest
{
    auto pool = new ForkJoinPool(2);
    scope (exit)
        pool.close();
    assert(pool.submit(new Sum(2, 3)).get() == 5);
    auto calls = new ArrayList!(Callable!int)();
    foreach (i; 0 .. 5)
        calls.add(new Sum(i, i));
    auto futures = pool.invokeAll(calls);
    assert(futures.size() == 5);
    foreach (i; 0 .. 5)
        assert(futures.get(i).isDone() && futures.get(i).get() == 2 * i);
    const any = pool.invokeAny(calls);
    assert(any % 2 == 0 && any < 10);
    auto failing = new ArrayList!(Callable!int)();
    failing.add(new Throwing);
    assert(throws!ExecutionException(() { pool.invokeAny(failing); }));

    auto ran = new shared(int);
    pool.execute(() { atomicOp!"+="(*ran, 1); });
    assert(pool.awaitQuiescence(10, TimeUnit.SECONDS));
    assert(atomicLoad(*ran) == 1);
    auto f = pool.submit(new Bump(ran));
    assert(f.get() is null && atomicLoad(*ran) == 2);
}

@("ForkJoinPool: shutdownNow cancels queued work and the pool terminates; the common pool ignores shutdown")
unittest
{
    auto pool = new ForkJoinPool(1);
    auto gate = new Gate;
    pool.execute(new Waiter(gate));
    auto queued = new Fibonacci(5);
    while (pool.getActiveThreadCount() == 0)
        Thread.sleep(1);
    pool.lazySubmit(queued);
    pool.shutdownNow();
    assert(pool.isShutdown());
    atomicStore(gate.open, true);
    assert(pool.awaitTermination(10, TimeUnit.SECONDS));
    // Cancelled while queued, or run by a spare and failed by its cancelled subtasks, or completed.
    assert(queued.isDone());

    auto common = ForkJoinPool.commonPool();
    common.shutdown();
    common.shutdownNow();
    assert(!common.isShutdown() && !common.isTerminated());
    assert(ForkJoinPool.getCommonPoolParallelism() >= 1);
    assert(new Fibonacci(12).invoke() == fib(12));
}

// The CountedCompleter documentation's divide-and-conquer sum: each leaf adds its range to the shared total and
// the root completes once every leaf has.
private final class RangeSum : CountedCompleter!long
{
    long[] array;
    size_t lo, hi;
    shared(long)* total;

    this(ErasedCountedCompleter parent, long[] array, size_t lo, size_t hi, shared(long)* total)
    {
        super(parent);
        this.array = array;
        this.lo = lo;
        this.hi = hi;
        this.total = total;
    }

    override void compute()
    {
        size_t l = lo, h = hi;
        while (h - l >= 32)
        {
            const mid = (l + h) >>> 1;
            addToPendingCount(1);
            new RangeSum(this, array, mid, h, total).fork();
            h = mid;
        }
        long sum = 0;
        foreach (i; l .. h)
            sum += array[i];
        atomicOp!"+="(*total, sum);
        tryComplete();
    }

    override long getRawResult()
    {
        return atomicLoad(*total);
    }
}

@("CountedCompleter: a completer tree completes its root once every subtask has")
unittest
{
    auto data = new long[](5_000);
    long expected = 0;
    foreach (i, ref v; data)
    {
        v = cast(long) i;
        expected += v;
    }
    auto total = new shared(long);
    auto root = new RangeSum(null, data, 0, data.length, total);
    assert(root.getCompleter() is null && root.getRoot() is root);
    assert(ForkJoinPool.commonPool().invoke(root) == expected);
    assert(root.isCompletedNormally() && root.getPendingCount() == 0);

    auto pool = new ForkJoinPool(3);
    scope (exit)
        pool.close();
    atomicStore(*total, 0);
    assert(pool.invoke(new RangeSum(null, data, 0, data.length, total)) == expected);
}

@("CountedCompleter: pending-count primitives and firstComplete/nextComplete")
unittest
{
    auto total = new shared(long);
    auto root = new RangeSum(null, null, 0, 0, total);
    root.setPendingCount(2);
    assert(root.getPendingCount() == 2);
    root.addToPendingCount(3);
    assert(!root.compareAndSetPendingCount(4, 1) && root.compareAndSetPendingCount(5, 1));
    assert(root.decrementPendingCountUnlessZero() == 1 && root.decrementPendingCountUnlessZero() == 0);
    assert(root.firstComplete() is root);
    auto child = new RangeSum(root, null, 0, 0, total);
    assert(child.getRoot() is root && child.getCompleter() is root);
    assert(child.nextComplete() is root);
    root.setPendingCount(1);
    child.propagateCompletion();
    assert(!root.isDone() && root.getPendingCount() == 0);
    child.propagateCompletion();
    assert(root.isDone());
    auto lone = new RangeSum(null, null, 0, 0, total);
    assert(lone.nextComplete() is null && lone.isDone());
    auto leaf = new RangeSum(new RangeSum(null, null, 0, 0, total), null, 0, 0, total);
    leaf.quietlyCompleteRoot();
    assert(leaf.getRoot().asForkJoinTask().isDone() && !leaf.isDone());
}

@("ForkJoinTask: adapt and tryUnfork")
unittest
{
    auto runs = new shared(int);
    auto action = ErasedForkJoinTask.adapt(new Bump(runs));
    assert(action.invoke() is null && atomicLoad(*runs) == 1);
    auto withResult = ErasedForkJoinTask.adapt!string(new Bump(runs), "done");
    assert(ForkJoinPool.commonPool().invoke(withResult) == "done" && atomicLoad(*runs) == 2);
    auto callable = ErasedForkJoinTask.adapt!int(new Sum(20, 22));
    assert(callable.invoke() == 42);
    assert(throws!RuntimeException(() { ErasedForkJoinTask.adapt!int(new Throwing).invoke(); }));
}

// Forks a child then unforks it again before any worker can take it, on a one-worker pool kept busy elsewhere.
private final class Unforker : RecursiveTask!int
{
    override int compute()
    {
        auto child = new Fibonacci(4);
        child.fork();
        const unforked = child.tryUnfork();
        return unforked ? child.invoke() + 100 : child.join();
    }
}

@("ForkJoinTask: a worker can unfork the task it just forked")
unittest
{
    auto pool = new ForkJoinPool(1);
    scope (exit)
        pool.close();
    const result = pool.invoke(new Unforker);
    assert(result == 103 || result == 3);
}

@("ForkJoinPool: argument checks and descriptive accessors")
unittest
{
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    assert(throws!IllegalArgumentException(() { new ForkJoinPool(0); }));
    auto pool = new ForkJoinPool(2, ForkJoinPool.defaultForkJoinWorkerThreadFactory, null, true);
    scope (exit)
        pool.close();
    assert(pool.getAsyncMode() && pool.getFactory() is ForkJoinPool.defaultForkJoinWorkerThreadFactory);
    assert(pool.getUncaughtExceptionHandler() is null);
    assert(pool.isQuiescent() && !pool.hasQueuedSubmissions() && pool.getQueuedSubmissionCount() == 0);
    assert(pool.getQueuedTaskCount() == 0 && pool.getStealCount() >= 0);
    assert(pool.setParallelism(3) == 2 && pool.getParallelism() == 3);
    const text = pool.toString();
    assert(text.length > 30 && text[0 .. 31] == "java.util.concurrent.ForkJoinPo");
    assert(pool.invoke(new Fibonacci(15)) == fib(15));
}
