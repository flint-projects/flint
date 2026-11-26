/++
`statelessInstance` and `sharedInstance` across threads: druntime's `Thread.start` is `@system`, so this check lives in a test module
without `@safe:`, as the other thread tests do.
+/
module flint.engine.aot.constant_test;

import core.thread : Thread;
import flint.engine.aot.objects : sharedInstance, statelessInstance;

private final class Shared
{
}

unittest
{
    // Another thread gets the very same object, not a thread-local copy, and synchronizing on it works.
    Shared seen;
    auto thread = new Thread({ seen = statelessInstance!Shared(); });
    thread.start();
    thread.join();
    assert(seen !is null && seen is statelessInstance!Shared());
    synchronized (seen)
    {
    }
}

private final class Counted
{
    static shared int constructed;
    int[] values;

    this() @safe
    {
        import core.atomic : atomicOp;

        atomicOp!"+="(constructed, 1);
        values = [1, 2, 3];
    }
}

private final class Racer
{
    Counted seen;

    void run()
    {
        seen = sharedInstance!Counted();
    }
}

unittest
{
    import core.atomic : atomicLoad;

    // Eight threads race for the first instance: the constructor runs once, and every thread sees the one fully
    // constructed object (ThreadSanitizer-clean under the sanitize profile).
    Racer[8] racers;
    Thread[8] threads;
    foreach (i; 0 .. threads.length)
    {
        racers[i] = new Racer;
        threads[i] = new Thread(&racers[i].run);
    }
    foreach (thread; threads)
        thread.start();
    foreach (thread; threads)
        thread.join();
    foreach (racer; racers)
        assert(racer.seen !is null && racer.seen is sharedInstance!Counted() && racer.seen.values == [
        1, 2, 3
    ]);
    assert(atomicLoad(Counted.constructed) == 1);
}

/// Without `@safe:` here, this constructor is `@system`.
private final class SystemConstructed
{
    this()
    {
    }
}

private final class Slow
{
    static shared int attempts;

    this() @safe
    {
        import core.atomic : atomicOp;
        import core.time : dur;

        // The first attempt holds construction for 300 ms and then throws; the second succeeds.
        if (atomicOp!"+="(attempts, 1) == 1)
        {
            Thread.sleep(dur!"msecs"(300));
            throw new Exception("first attempt");
        }
    }
}

private final class SlowWaiter
{
    Slow seen;
    bool failed;

    void run()
    {
        try
            seen = sharedInstance!Slow();
        catch (Exception e)
            failed = e.msg == "first attempt";
    }
}

private double cpuSeconds()
{
    import core.sys.posix.sys.resource : RUSAGE_SELF, getrusage, rusage;

    rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

unittest
{
    // Negative: @safe code cannot reach a @system constructor through sharedInstance.
    static assert(!__traits(compiles, () @safe { return sharedInstance!SystemConstructed(); }));
}

unittest
{
    import core.atomic : atomicLoad;

    // Five threads race; the winner's constructor holds construction for 300 ms and throws. The four waiters back off
    // instead of spinning (well under one core between them), then one of them constructs, and the rest get that
    // object.
    SlowWaiter[5] waiters;
    Thread[5] threads;
    foreach (i; 0 .. threads.length)
    {
        waiters[i] = new SlowWaiter;
        threads[i] = new Thread(&waiters[i].run);
    }
    const before = cpuSeconds();
    foreach (thread; threads)
        thread.start();
    foreach (thread; threads)
        thread.join();
    const used = cpuSeconds() - before;
    size_t failures;
    Slow instance;
    foreach (waiter; waiters)
    {
        if (waiter.failed)
        {
            failures++;
            continue;
        }
        assert(waiter.seen !is null && (instance is null || instance is waiter.seen));
        instance = waiter.seen;
    }
    assert(failures == 1 && instance is sharedInstance!Slow() && atomicLoad(Slow.attempts) == 2);
    assert(used < 0.3, "waiters back off rather than spin");
}
