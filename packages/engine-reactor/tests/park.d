module flint.engine.reactor.park_test;

import core.atomic : atomicLoad, atomicStore;
import core.lifetime : move;
import flint.arena : Status;
import flint.conc : CancelSource, Context, Deadline;
import flint.conc.parker : Parker;
import flint.engine.reactor : Backend, Reactor, ReactorOptions, TaskContext;

@safe:

private ReactorOptions options()
{
    ReactorOptions result;
    result.cores = 1;
    result.fiberPoolSize = 4;
    version (linux)
        result.backend = Backend.epoll;
    return result;
}

private final class FiberHandoff
{
    Parker parker;
    shared bool ready;
    bool parkerResumed;
    bool otherRan;

    this()
    {
        parker = new Parker;
    }

    void waiter() nothrow @nogc
    {
        // Untimed: only the other fiber's unpark can end it, so the worker must keep running that fiber.
        while (!atomicLoad(ready))
            parker.park();
        assert(otherRan);
        parkerResumed = true;
        Reactor.current().stop();
    }

    void releaser() nothrow @nogc
    {
        otherRan = true;
        atomicStore(ready, true);
        parker.unpark();
    }
}

@("a parked task fiber yields its worker, and another fiber's unpark resumes it")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto handoff = new FiberHandoff;
    assert(reactor.value.postStartup(0, &handoff.waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, &handoff.releaser, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(handoff.parkerResumed);
}

private final class TimedPark
{
    Parker parker;
    long waited;
    uint ticks;

    this()
    {
        parker = new Parker;
    }

    void waiter() nothrow @nogc
    {
        const start = Deadline.afterMillis(0).monotonicNanoseconds;
        parker.parkNanos(20_000_000);
        waited = Deadline.afterMillis(0).monotonicNanoseconds - start;
        Reactor.current().stop();
    }

    void ticker() nothrow @nogc
    {
        // Runs while the other fiber is parked: the park suspended the task, not the worker thread.
        while (Reactor.current().yieldUntil(Deadline.afterMillis(1)).code == Status.ok)
            ++ticks;
    }
}

@("a timed park on a fiber ends at its deadline while the worker runs other fibers")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto timed = new TimedPark;
    assert(reactor.value.postStartup(0, &timed.waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, &timed.ticker, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(timed.waited >= 19_000_000, "the park ended before its deadline");
    assert(timed.ticks >= 3, "the worker was blocked during the park");
}

private final class RemoteUnpark
{
    Parker parker;
    shared bool parked;
    shared bool released;
    bool resumed;

    this()
    {
        parker = new Parker;
    }

    void waiter() nothrow @nogc
    {
        atomicStore(parked, true);
        while (!atomicLoad(released))
            parker.park();
        resumed = true;
        Reactor.current().stop();
    }
}

@("an unpark from a plain thread resumes a parked task fiber")
@system unittest
{
    import core.thread : Thread;
    import core.time : dur;

    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto remote = new RemoteUnpark;
    auto other = new Thread({
        while (!atomicLoad(remote.parked))
            Thread.sleep(dur!"usecs"(100));
        Thread.sleep(dur!"msecs"(2));
        atomicStore(remote.released, true);
        remote.parker.unpark();
    });
    other.start();
    assert(reactor.value.postStartup(0, &remote.waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    other.join();
    assert(remote.resumed);
}

private final class CancelledPark
{
    CancelSource source;
    Parker parker;
    bool returned;

    this()
    {
        parker = new Parker;
    }

    void waiter() nothrow @nogc
    {
        // Nothing unparks this fiber: cancelling its task must still end the untimed park.
        parker.park();
        returned = true;
        Reactor.current().stop();
    }

    void cancel() nothrow @nogc
    {
        source.cancel();
    }
}

@("cancelling a parked task ends its untimed park")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto cancelled = new CancelledPark;
    auto created = CancelSource.create(Context.init, Deadline.none);
    assert(created.ok());
    move(created.value, cancelled.source);
    assert(reactor.value.postStartup(0, &cancelled.waiter, TaskContext(1,
            cancelled.source.context())).code == Status.ok);
    assert(reactor.value.postStartup(0, &cancelled.cancel, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(cancelled.returned);
}

private final class SharedParker
{
    Parker parker;
    shared bool released;
    uint resumed;

    this()
    {
        parker = new Parker;
    }

    void waiter() nothrow @nogc
    {
        // Two tasks on one parker, as fibers that share their worker's Java Thread: neither may lose the wake.
        while (!atomicLoad(released))
            parker.park();
        if (++resumed == 2)
            Reactor.current().stop();
    }

    void releaser() nothrow @nogc
    {
        cast(void) Reactor.current().yieldUntil(Deadline.afterMillis(3));
        atomicStore(released, true);
        parker.unpark();
    }
}

@("two tasks parked on one parker both resume after one unpark")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto shared_ = new SharedParker;
    assert(reactor.value.postStartup(0, &shared_.waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, &shared_.waiter, TaskContext(2)).code == Status.ok);
    assert(reactor.value.postStartup(0, &shared_.releaser, TaskContext(3)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(shared_.resumed == 2);
}
