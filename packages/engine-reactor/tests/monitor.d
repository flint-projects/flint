module flint.engine.reactor.monitor_test;

import flint.arena : Status;
import flint.conc : Deadline;
import flint.conc.monitor : Entered, monitorEnter, monitorExit, monitorNotify, monitorWait, reserveMonitor;
import flint.conc.parker : Parker;
import flint.conc.parklock : Waited;
import flint.engine.reactor : Backend, Reactor, ReactorOptions, TaskContext;

@safe:

// One worker: a fiber that blocked its thread instead of suspending would hang these tests.
private ReactorOptions options()
{
    ReactorOptions result;
    result.cores = 1;
    result.fiberPoolSize = 4;
    version (linux)
        result.backend = Backend.epoll;
    return result;
}

private final class WaitAndNotify
{
    Object obj;
    Parker first, second;
    bool go, firstDone, secondEntered;

    this()
    {
        obj = new Object;
        first = new Parker;
        second = new Parker;
    }

    void waiter() nothrow @nogc
    {
        assert(monitorEnter(obj, first) == Entered.acquired);
        while (!go)
            assert(monitorWait(obj, first, long.max, null) == Waited.acquired);
        assert(secondEntered);
        assert(monitorExit(obj, first));
        firstDone = true;
        Reactor.current().stop();
    }

    void notifier() nothrow @nogc
    {
        // The waiter's monitorWait released the monitor and suspended only its fiber.
        assert(monitorEnter(obj, second) == Entered.acquired);
        secondEntered = true;
        go = true;
        assert(monitorNotify(obj, second));
        assert(monitorExit(obj, second));
    }
}

@("monitor: a fiber's wait suspends it, and another fiber on the same worker enters and notifies")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto test = new WaitAndNotify;
    reserveMonitor(test.obj);
    assert(reactor.value.postStartup(0, &test.waiter, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, &test.notifier, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(test.firstDone);
}

private final class Contended
{
    Object obj;
    Parker holder, contender;
    bool holderLeft, contenderEntered, enteredAfterExit;

    this()
    {
        obj = new Object;
        holder = new Parker;
        contender = new Parker;
    }

    void hold() nothrow @nogc
    {
        assert(monitorEnter(obj, holder) == Entered.acquired);
        // Let the contender run and block on the monitor; this fiber keeps holding it meanwhile.
        Reactor.current().yieldUntil(Deadline.afterMillis(5));
        assert(!contenderEntered, "the monitor was entered while held");
        holderLeft = true;
        assert(monitorExit(obj, holder));
    }

    void contend() nothrow @nogc
    {
        assert(monitorEnter(obj, contender) == Entered.acquired);
        contenderEntered = true;
        enteredAfterExit = holderLeft;
        assert(monitorExit(obj, contender));
        Reactor.current().stop();
    }
}

@("monitor: a fiber waiting to enter a held monitor suspends until the holder fiber exits")
unittest
{
    auto reactor = Reactor.create(options());
    assert(reactor.ok());
    auto test = new Contended;
    reserveMonitor(test.obj);
    assert(reactor.value.postStartup(0, &test.hold, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, &test.contend, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(test.contenderEntered && test.enteredAfterExit);
}
