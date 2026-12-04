// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent.CompletableFuture.
module flint.java.util.concurrent.completablefuture_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.cancellationexception : CancellationException;
import flint.java.util.concurrent.completablefuture : CompletableFuture, ErasedCompletableFuture;
import flint.java.util.concurrent.completionexception : CompletionException;
import flint.java.util.concurrent.completionstage : CompletionStage;
import flint.java.util.concurrent.executionexception : ExecutionException;
import flint.java.util.concurrent.executor : Executor;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.future : FutureState;
import flint.java.util.concurrent.timeoutexception : TimeoutException;
import flint.java.util.function_.function_ : Function;

@safe:

private bool throws(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E)
        return true;
    return false;
}

// Runs every task on the calling thread and counts them.
private final class Direct : Executor
{
    shared int runs;

    void execute(Runnable r)
    {
        atomicOp!"+="(runs, 1);
        r.run();
    }
}

private CompletionStage!size_t tenTimes(size_t n, Executor pool)
{
    return CompletableFuture!size_t.supplyAsync(() => n * 10, pool);
}

private int failWith(string message)
{
    throw new IllegalStateException(message);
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

@("CompletableFuture: complete, get, join, getNow and the state queries")
unittest
{
    auto f = new CompletableFuture!int();
    assert(!f.isDone() && f.getNow(7) == 7 && f.state() == FutureState.RUNNING);
    assert(throws!IllegalStateException(() { f.resultNow(); }));
    assert(f.complete(42) && !f.complete(43));
    assert(f.isDone() && f.get() == 42 && f.join() == 42 && f.getNow(7) == 42 && f.resultNow() == 42);
    assert(f.state() == FutureState.SUCCESS && !f.isCompletedExceptionally());
    assert(f.toString() == "java.util.concurrent.CompletableFuture[Completed normally]");

    auto s = CompletableFuture!string.completedFuture("x");
    assert(s.join() == "x");
    auto n = CompletableFuture!Object.completedFuture(null);
    assert(n.isDone() && n.join() is null);
    f.obtrudeValue(5);
    assert(f.join() == 5);
}

@("CompletableFuture: exceptional completion and cancellation report as Java does")
unittest
{
    auto f = new CompletableFuture!int();
    auto boom = new IllegalStateException("boom");
    assert(f.completeExceptionally(boom));
    assert(f.isCompletedExceptionally() && !f.isCancelled() && f.state() == FutureState.FAILED);
    assert(f.exceptionNow() is boom);
    try
    {
        f.get();
        assert(false);
    }
    catch (ExecutionException e)
        assert(e.getCause() is boom);
    try
    {
        f.join();
        assert(false);
    }
    catch (CompletionException e)
        assert(e.getCause() is boom);
    import flint.java.lang.throwable : javaToString;

    const expected = "java.util.concurrent.CompletableFuture[Completed exceptionally: " ~ javaToString(boom) ~ "]";
    assert(f.toString() == expected);

    auto c = new CompletableFuture!int();
    assert(c.cancel(true) && c.isCancelled() && c.isCompletedExceptionally());
    assert(c.state() == FutureState.CANCELLED);
    assert(throws!CancellationException(() { c.join(); }));
    assert(throws!CancellationException(() { c.get(); }));
    assert(throws!IllegalStateException(() { c.exceptionNow(); }));

    auto failed = CompletableFuture!int.failedFuture(boom);
    assert(failed.isCompletedExceptionally());
    assert(throws!TimeoutException(() { new CompletableFuture!int().get(2, TimeUnit.MILLISECONDS); }));
}

@("CompletableFuture: dependents run in order once the source completes, on the caller or an executor")
unittest
{
    auto f = new CompletableFuture!int();
    auto doubled = f.thenApply((int x) => x * 2);
    auto text = doubled.thenApply((int x) => x == 84 ? "yes" : "no");
    auto seen = new shared(int);
    auto accepted = f.thenAccept((int x) { atomicStore(*seen, x); });
    auto ran = new shared(int);
    auto after = accepted.thenRun(() { atomicOp!"+="(*ran, 1); });
    assert(f.getNumberOfDependents() == 2 && !text.isDone());
    f.complete(42);
    assert(doubled.join() == 84 && text.join() == "yes" && atomicLoad(*seen) == 42);
    assert(after.join() is null && atomicLoad(*ran) == 1);

    auto direct = new Direct;
    auto viaExecutor = f.thenApplyAsync((int x) => x + 1, direct);
    assert(viaExecutor.join() == 43 && atomicLoad(direct.runs) == 1);
    auto iface = f.thenApply(Function!(int, long).of((int x) => cast(long) x * 3));
    assert(iface.join() == 126);
}

@("CompletableFuture: supplyAsync and runAsync on the default executor and on a pool")
unittest
{
    auto f = CompletableFuture!int.supplyAsync(() => 6 * 7);
    assert(f.get() == 42);
    auto pool = new ForkJoinPool(2);
    scope (exit)
        pool.close();
    auto g = CompletableFuture!string.supplyAsync(() => "pool", pool);
    assert(g.join() == "pool");
    auto ran = new shared(int);
    auto r = CompletableFuture!Object.runAsync(new Bump(ran), pool);
    assert(r.join() is null && atomicLoad(*ran) == 1);
    auto chained = g.thenApplyAsync((string s) => s.length).thenCompose((size_t n) => tenTimes(n, pool));
    assert(chained.join() == 40);
    assert(throws!ExecutionException(() {
            CompletableFuture!int.supplyAsync(() => failWith("async")).get();
        }));
}

@("CompletableFuture: exceptionally, handle and whenComplete see the failure")
unittest
{
    auto f = new CompletableFuture!int();
    auto recovered = f.exceptionally((Throwable t) => -1);
    auto handled = f.handle((int v, Throwable t) => t is null ? "ok" : "failed");
    auto seen = new shared(bool);
    auto watched = f.whenComplete((int v, Throwable t) { atomicStore(*seen, t !is null); });
    auto failed = f.thenApply((int x) => x + 1);
    f.completeExceptionally(new IllegalStateException("x"));
    assert(recovered.join() == -1 && handled.join() == "failed" && atomicLoad(*seen));
    assert(watched.isCompletedExceptionally() && failed.isCompletedExceptionally());
    try
    {
        failed.join();
        assert(false);
    }
    catch (CompletionException e)
        assert(cast(IllegalStateException) e.getCause() !is null);

    auto good = CompletableFuture!int.completedFuture(3);
    assert(good.exceptionally((Throwable t) => -1).join() == 3);
    auto composed = f.exceptionallyCompose(
            (Throwable t) => cast(CompletionStage!int) CompletableFuture!int.completedFuture(9));
    assert(composed.join() == 9);
    auto throwing = good.thenApply((int x) => failWith("in fn"));
    assert(throwing.isCompletedExceptionally());
}

@("CompletableFuture: combinators over two stages")
unittest
{
    auto a = new CompletableFuture!int();
    auto b = new CompletableFuture!string();
    auto combined = a.thenCombine(b, (int x, string s) => s ~ "=" ~ (x == 1 ? "1" : "?"));
    auto both = new shared(int);
    auto accepted = a.thenAcceptBoth(b, (int x, string s) {
        atomicStore(*both, x + cast(int) s.length);
    });
    auto ranBoth = a.runAfterBoth(b, () {});
    auto either = new CompletableFuture!int();
    auto applied = a.applyToEither(either, (int x) => x * 100);
    auto acceptedEither = new shared(int);
    auto ae = a.acceptEither(either, (int x) { atomicStore(*acceptedEither, x); });
    auto re = a.runAfterEither(b, () {});
    a.complete(1);
    assert(applied.join() == 100 && atomicLoad(*acceptedEither) == 1 && ae.isDone() && re.isDone());
    assert(!combined.isDone() && !ranBoth.isDone());
    b.complete("one");
    assert(combined.join() == "one=1" && atomicLoad(*both) == 4 && ranBoth.join() is null && accepted.isDone());
}

@("CompletableFuture: allOf and anyOf")
unittest
{
    auto x = new CompletableFuture!int();
    auto y = new CompletableFuture!string();
    auto all = ErasedCompletableFuture.allOf(x, y);
    auto any = ErasedCompletableFuture.anyOf(x, y);
    assert(!all.isDone() && !any.isDone());
    y.complete("first");
    assert(!all.isDone() && any.isDone());
    x.complete(2);
    assert(all.join() is null);
    assert(ErasedCompletableFuture.allOf().isDone());
    auto failing = new CompletableFuture!int();
    auto allFail = ErasedCompletableFuture.allOf(failing, x);
    failing.completeExceptionally(new IllegalStateException("f"));
    assert(allFail.isCompletedExceptionally());
}

@("CompletableFuture: a long dependent chain completes without deep recursion")
unittest
{
    auto head = new CompletableFuture!int();
    CompletableFuture!int tail = head;
    foreach (i; 0 .. 20_000)
        tail = tail.thenApply((int x) => x + 1);
    head.complete(0);
    assert(tail.join() == 20_000);
}

@("CompletableFuture: orTimeout, completeOnTimeout and delayedExecutor")
unittest
{
    auto slow = new CompletableFuture!int();
    slow.orTimeout(5, TimeUnit.MILLISECONDS);
    try
    {
        slow.join();
        assert(false);
    }
    catch (CompletionException e)
        assert(cast(TimeoutException) e.getCause() !is null);

    auto defaulted = new CompletableFuture!int();
    defaulted.completeOnTimeout(11, 5, TimeUnit.MILLISECONDS);
    assert(defaulted.join() == 11);

    auto fast = new CompletableFuture!int();
    fast.orTimeout(10, TimeUnit.SECONDS);
    fast.complete(1);
    assert(fast.join() == 1);

    auto direct = new Direct;
    auto later = ErasedCompletableFuture.delayedExecutor(5, TimeUnit.MILLISECONDS, direct);
    auto viaDelay = CompletableFuture!int.supplyAsync(() => 3, later);
    assert(viaDelay.get(10, TimeUnit.SECONDS) == 3 && atomicLoad(direct.runs) == 1);
}

@("CompletableFuture: a minimal stage refuses completion and inspection, and its dependents stay minimal")
unittest
{
    auto f = new CompletableFuture!int();
    auto stage = f.minimalCompletionStage();
    auto minimal = cast(CompletableFuture!int) cast(Object) stage;
    assert(minimal !is null);
    assert(throws!UnsupportedOperationException(() { minimal.complete(1); }));
    assert(throws!UnsupportedOperationException(() { minimal.join(); }));
    assert(throws!UnsupportedOperationException(() { minimal.isDone(); }));
    auto dependent = stage.thenApply((int x) => x + 1);
    auto copy = stage.toCompletableFuture();
    f.complete(1);
    assert(copy.join() == 1);
    assert(dependent.toCompletableFuture().join() == 2);
    assert(throws!UnsupportedOperationException(() {
            (cast(CompletableFuture!int) cast(Object) dependent).join();
        }));
    auto done = CompletableFuture!int.completedStage(5);
    assert(done.toCompletableFuture().join() == 5);
    assert(CompletableFuture!int.failedStage(new RuntimeException("x")).toCompletableFuture()
            .isCompletedExceptionally());
    auto plain = f.copy();
    assert(plain.join() == 1);
}

@("CompletableFuture: get throws InterruptedException for an interrupted caller; join keeps the interrupt")
unittest
{
    import flint.java.lang.interruptedexception : InterruptedException;

    auto f = new CompletableFuture!int();
    Thread.currentThread().interrupt();
    assert(throws!InterruptedException(() { f.get(); }));
    assert(!Thread.interrupted());
    Thread.currentThread().interrupt();
    assert(throws!InterruptedException(() { f.get(1, TimeUnit.SECONDS); }));
    assert(!Thread.interrupted());

    auto later = new CompletableFuture!int();
    later.completeOnTimeout(5, 5, TimeUnit.MILLISECONDS);
    Thread.currentThread().interrupt();
    assert(later.join() == 5);
    assert(Thread.interrupted());
}

@("CompletableFuture: thenCompose relays the composed stage's result or failure, sync and async")
unittest
{
    auto source = new CompletableFuture!int();
    auto inner = new CompletableFuture!string();
    auto composed = source.thenCompose((int x) => cast(CompletionStage!string) inner);
    auto composedAsync = source.thenComposeAsync(
            (int x) => cast(CompletionStage!string) CompletableFuture!string.completedFuture("async"));
    source.complete(1);
    assert(!composed.isDone() && composedAsync.join() == "async");
    inner.completeExceptionally(new IllegalStateException("inner"));
    try
    {
        composed.join();
        assert(false);
    }
    catch (CompletionException e)
        assert(cast(IllegalStateException) e.getCause() !is null);
    auto nullStage = CompletableFuture!int.completedFuture(1).thenCompose((int x) => cast(CompletionStage!int) null);
    assert(nullStage.isCompletedExceptionally());
}
