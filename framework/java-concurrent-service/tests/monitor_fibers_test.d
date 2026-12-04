/++
Java monitors (B27: `enterSynchronized`, `exitSynchronized`, `objectWait`, `objectNotify`, `holdsMonitor`) on reactor
task fibers, with no `Thread` identity provider installed: the fibers of one worker share that worker's `Thread`, and
each must still be its own monitor owner (engines-3, `flint.conc.parker.taskParker`). Before it, a second fiber
entered a monitor the first held, as if re-entering it (engines-2's probe).

Reactor tasks are `nothrow @nogc` by type, and these bodies call the monitor engine, which may throw and allocates
an exception on failure; `task` bridges them, failing the test on any exception.
+/
module flint.java.util.concurrent.monitor_fibers_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import core.time : MonoTime;
import flint.arena : Status;
import flint.conc : Deadline;
import flint.engine.reactor : Reactor, ReactorOptions, TaskContext, TaskDelegate;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.locks.internal.monitor : enterSynchronized, exitSynchronized, holdsMonitor,
    objectNotify, objectWait;

@safe:

// One worker unless a test asks for more: a fiber that blocked its OS thread would hang the test instead of passing.
private ReactorOptions options(uint cores = 1)
{
    ReactorOptions result;
    result.cores = cores;
    result.fiberPoolSize = 8;
    return result;
}

// SAFETY: test-only bridge from a throwing, allocating test body to the reactor's `nothrow @nogc` task type. The
// body's exceptions are caught here (an escaping one fails the test), and GC allocation on a task fiber is sound at
// run time: the pool fibers' stacks are registered with the collector; `@nogc` is the reactor's static budget only.
private TaskDelegate task(void delegate() @safe run) @trusted
{
    void delegate() @safe nothrow guarded = () nothrow {
        try
            run();
        catch (Exception e)
            assert(false, e.msg);
    };
    return cast(TaskDelegate) guarded;
}

private long nowNanos() @trusted nothrow @nogc
{
    return MonoTime.currTime.ticks;
}

@("B27: a fiber contending for a monitor another fiber on the same worker holds waits for it (no provider)")
unittest
{
    // engines-2's probe as a regression test: the holder yields for 20 ms inside the monitor.
    auto obj = new Object;
    bool held, holderDone, enteredWhileHeld, contenderEntered;
    long waitedNanos;
    int[] order;
    auto holder = task(() {
        enterSynchronized(obj);
        held = true;
        order ~= 1;
        Reactor.current().yieldUntil(Deadline.afterMillis(20));
        held = false;
        order ~= 2;
        exitSynchronized(obj);
        holderDone = true;
    });
    auto contender = task(() {
        const start = nowNanos();
        enterSynchronized(obj);
        waitedNanos = nowNanos() - start;
        contenderEntered = true;
        enteredWhileHeld = held;
        order ~= 3;
        exitSynchronized(obj);
        Reactor.current().stop();
    });
    auto reactor = Reactor.create(options());
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, holder, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, contender, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(contenderEntered && holderDone);
    assert(!enteredWhileHeld, "the contender entered while the holder held the monitor");
    assert(order == [1, 2, 3], "entry order");
    assert(waitedNanos >= 15_000_000, "the contender waited for the holder's 20 ms");
}

@("B27: a fiber re-enters its own monitor, and holdsLock answers per fiber, not per shared Thread")
unittest
{
    auto obj = new Object;
    bool reentered, firstHoldsTwice, otherSawHeld, otherEnteredEarly, released;
    uint stage;
    auto first = task(() {
        enterSynchronized(obj);
        enterSynchronized(obj); // re-entry by the same fiber
        reentered = true;
        firstHoldsTwice = holdsMonitor(obj);
        stage = 1;
        Reactor.current().yieldUntil(Deadline.afterMillis(5));
        exitSynchronized(obj);
        // Still held once: the other fiber must not be in yet.
        Reactor.current().yieldUntil(Deadline.afterMillis(5));
        stage = 2;
        exitSynchronized(obj);
        released = !holdsMonitor(obj);
    });
    auto second = task(() {
        while (stage == 0)
            Reactor.current().yieldUntil(Deadline.afterMillis(1));
        otherSawHeld = !holdsMonitor(obj); // the other fiber holds it, this one doesn't
        enterSynchronized(obj);
        otherEnteredEarly = stage != 2;
        exitSynchronized(obj);
        Reactor.current().stop();
    });
    auto reactor = Reactor.create(options());
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, first, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, second, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(reentered && firstHoldsTwice && released);
    assert(otherSawHeld, "holdsLock is per fiber");
    assert(!otherEnteredEarly, "the second fiber entered before the first left both holds");
}

@("B27: wait and notify between two fibers on one worker")
unittest
{
    auto obj = new Object;
    bool ready, waiterWoke, notifierEnteredDuringWait;
    auto waiter = task(() {
        enterSynchronized(obj);
        while (!ready)
            objectWait(obj, 0); // releases the monitor and suspends only this fiber
        waiterWoke = true;
        exitSynchronized(obj);
        Reactor.current().stop();
    });
    auto notifier = task(() {
        enterSynchronized(obj); // possible only because the waiter's wait released the monitor
        notifierEnteredDuringWait = !waiterWoke;
        ready = true;
        objectNotify(obj);
        exitSynchronized(obj);
    });
    auto reactor = Reactor.create(options());
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, notifier, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(notifierEnteredDuringWait && waiterWoke);
}

@("B27: fibers on two workers keep one counter consistent under a monitor")
unittest
{
    enum perFiber = 2_000;
    enum fibersPerWorker = 4;
    auto obj = new Object;
    shared int inside;
    shared int overlaps;
    int counter;
    shared uint finished;
    Reactor* owner;
    auto body = task(() {
        foreach (i; 0 .. perFiber)
        {
            enterSynchronized(obj);
            if (atomicOp!"+="(inside, 1) != 1)
                atomicOp!"+="(overlaps, 1);
            ++counter;
            if (i % 64 == 0)
                Reactor.current().yieldUntil(Deadline.afterMillis(0)); // yield while holding it
            atomicOp!"-="(inside, 1);
            exitSynchronized(obj);
        }
        if (atomicOp!"+="(finished, 1) == 2 * fibersPerWorker)
            Reactor.current().stop();
    });
    auto reactor = Reactor.create(options(2));
    assert(reactor.ok);
    foreach (core; 0 .. 2)
        foreach (index; 0 .. fibersPerWorker)
            assert(reactor.value.postStartup(core, body, TaskContext(core * 10 + index)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(atomicLoad(overlaps) == 0, "two owners were inside the monitor at once");
    assert(counter == 2 * fibersPerWorker * perFiber);
}

@("B27: a platform thread and a fiber contend for one monitor; the fiber suspends, its worker keeps running")
unittest
{
    import core.thread.osthread : OsThread = Thread;

    auto obj = new Object;
    shared bool threadHolds, release, threadLeft;
    bool fiberEnteredAfterThread, otherFiberRan;
    auto platform = new OsThread(() {
        enterSynchronized(obj);
        atomicStore(threadHolds, true);
        while (!atomicLoad(release))
            OsThread.yield();
        atomicStore(threadLeft, true);
        exitSynchronized(obj);
    });
    () @trusted { platform.start(); }();
    while (!atomicLoad(threadHolds))
        () @trusted { OsThread.yield(); }();
    auto contender = task(() {
        enterSynchronized(obj); // the thread holds it: this fiber suspends
        fiberEnteredAfterThread = atomicLoad(threadLeft);
        exitSynchronized(obj);
        Reactor.current().stop();
    });
    auto other = task(() {
        // Runs on the same worker while the contender waits, then lets the thread go.
        Reactor.current().yieldUntil(Deadline.afterMillis(5));
        otherFiberRan = true;
        atomicStore(release, true);
    });
    auto reactor = Reactor.create(options());
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, contender, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, other, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    () @trusted { platform.join(); }();
    assert(otherFiberRan, "the worker kept running another fiber while one waited");
    assert(fiberEnteredAfterThread);
}

@("B27: the fibers of one worker share a Thread object without a provider, and still are separate owners")
unittest
{
    // The premise of the tests above, checked: no identity provider is installed in this package's tests.
    auto obj = new Object;
    Object[2] threads;
    bool[2] held;
    uint step;
    auto a = task(() {
        threads[0] = Thread.currentThread();
        enterSynchronized(obj);
        held[0] = holdsMonitor(obj);
        step = 1;
        while (step < 2)
            Reactor.current().yieldUntil(Deadline.afterMillis(1));
        exitSynchronized(obj);
    });
    auto b = task(() {
        while (step < 1)
            Reactor.current().yieldUntil(Deadline.afterMillis(1));
        threads[1] = Thread.currentThread();
        held[1] = holdsMonitor(obj);
        step = 2;
        Reactor.current().stop();
    });
    auto reactor = Reactor.create(options());
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, a, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, b, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(threads[0] is threads[1], "without a provider the fibers share their worker's Thread");
    assert(held[0] && !held[1], "yet the monitor knows which fiber holds it");
}
