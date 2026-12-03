module flint.conc.monitor_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import core.thread : Thread;
import core.time : dur;
import flint.conc.monitor : Entered, monitorEnter, monitorExit, monitorHeldBy, monitorNotify,
    monitorNotifyAll, monitorsInUse, monitorTryEnter, monitorWait, reserveMonitor;
import flint.conc.parker : Parker;
import flint.conc.parklock : monotonicNow, Waited;

@safe:

// What a caller of the engine does: enter, adding a spare entry whenever the stripe has none.
private void enter(Object obj, Parker self) nothrow
{
    while (monitorEnter(obj, self) == Entered.needsEntry)
        reserveMonitor(obj);
}

private final class Box
{
    long value;
}

@("monitor: an object nobody synchronizes on has no entry, and non-owners are refused")
unittest
{
    auto obj = new Box, self = new Parker;
    assert(!monitorExit(obj, self), "exit of a monitor nobody holds");
    assert(!monitorNotify(obj, self) && !monitorNotifyAll(obj, self));
    assert(monitorWait(obj, self, long.max, null) == Waited.notOwner);
    assert(!monitorHeldBy(obj, self));
}

@("monitor: entries nest per thread, exits check the owner, and the entry is recycled after the last exit")
unittest
{
    auto obj = new Box, a = new Parker, b = new Parker;
    const before = monitorsInUse();
    enter(obj, a);
    enter(obj, a);
    assert(monitorHeldBy(obj, a) && !monitorHeldBy(obj, b));
    assert(monitorsInUse() == before + 1, "one entry per object, not per hold");
    assert(monitorTryEnter(obj, b) == Entered.busy, "another thread cannot take a held monitor");
    assert(!monitorExit(obj, b), "only the owner exits");
    assert(monitorExit(obj, a) && monitorHeldBy(obj, a));
    assert(monitorExit(obj, a) && !monitorHeldBy(obj, a));
    assert(!monitorExit(obj, a), "no hold is left");
    assert(monitorsInUse() == before, "the idle entry left the table");
    assert(monitorEnter(obj, b) == Entered.acquired, "the recycled entry serves the next enter");
    assert(monitorTryEnter(obj, b) == Entered.acquired, "the holder enters again");
    assert(monitorExit(obj, b));
    assert(monitorExit(obj, b));
    assert(monitorsInUse() == before);
}

@("monitor: 300 objects held at once by one thread each get their own monitor across shared stripes")
unittest
{
    enum count = 300;
    auto self = new Parker, other = new Parker;
    Box[count] boxes;
    foreach (ref box; boxes)
    {
        box = new Box;
        enter(box, self);
    }
    assert(monitorsInUse() >= count);
    foreach (box; boxes)
    {
        assert(monitorHeldBy(box, self) && !monitorHeldBy(box, other));
        assert(monitorTryEnter(box, other) == Entered.busy);
    }
    foreach (i, box; boxes)
        if (i % 2 == 0)
            assert(monitorExit(box, self));
    foreach (i, box; boxes)
        assert(monitorHeldBy(box, self) == (i % 2 == 1), "an exit releases only its own object");
    foreach (i, box; boxes)
        if (i % 2 == 1)
            assert(monitorExit(box, self));
    assert(monitorsInUse() == 0);
}

@("monitor: four threads increment a counter 20,000 times each inside the monitor")
@system unittest
{
    enum threads = 4, rounds = 20_000;
    auto obj = new Box;
    Thread[threads] workers;
    foreach (ref worker; workers)
    {
        worker = new Thread({
            auto self = new Parker;
            foreach (_; 0 .. rounds)
            {
                enter(obj, self);
                ++obj.value;
                assert(monitorExit(obj, self));
            }
        });
        worker.start();
    }
    foreach (worker; workers)
        worker.join();
    assert(obj.value == threads * rounds && monitorsInUse() == 0);
}

@("monitor: wait releases every hold, notify wakes the waiter, and the holds come back")
@system unittest
{
    auto obj = new Box;
    auto self = new Parker;
    shared bool waiting, ready;
    auto other = new Thread({
        auto me = new Parker;
        while (!atomicLoad(waiting))
            Thread.sleep(dur!"usecs"(100));
        enter(obj, me);
        assert(!monitorHeldBy(obj, self), "wait released the monitor");
        atomicStore(ready, true);
        assert(monitorNotify(obj, me));
        assert(monitorExit(obj, me));
    });
    enter(obj, self);
    enter(obj, self);
    other.start();
    atomicStore(waiting, true);
    while (!atomicLoad(ready))
        assert(monitorWait(obj, self, long.max, null) == Waited.acquired);
    other.join();
    assert(monitorHeldBy(obj, self));
    assert(monitorExit(obj, self));
    assert(monitorExit(obj, self), "wait restored both holds");
    assert(!monitorExit(obj, self) && monitorsInUse() == 0);
}

@("monitor: a timed wait times out holding the monitor again, and abandon ends a wait")
unittest
{
    auto obj = new Box, self = new Parker;
    enter(obj, self);
    const start = monotonicNow();
    assert(monitorWait(obj, self, start + 2_000_000, null) == Waited.timedOut);
    assert(monotonicNow() - start >= 2_000_000 && monitorHeldBy(obj, self));
    self.unpark();
    assert(monitorWait(obj, self, long.max, () => true) == Waited.abandoned);
    assert(monitorHeldBy(obj, self) && monitorExit(obj, self) && monitorsInUse() == 0);
}

@("monitor: notifyAll wakes every waiter")
@system unittest
{
    enum count = 3;
    auto obj = new Box;
    shared int parked, woken;
    shared bool go;
    Thread[count] waiters;
    foreach (ref waiter; waiters)
    {
        waiter = new Thread({
            auto me = new Parker;
            enter(obj, me);
            atomicOp!"+="(parked, 1);
            while (!atomicLoad(go))
                monitorWait(obj, me, long.max, null);
            atomicOp!"+="(woken, 1);
            assert(monitorExit(obj, me));
        });
        waiter.start();
    }
    auto self = new Parker;
    while (atomicLoad(parked) != count)
        Thread.sleep(dur!"usecs"(200));
    // Each waiter is in the wait set once it released the monitor to us after counting itself.
    Thread.sleep(dur!"msecs"(5));
    enter(obj, self);
    atomicStore(go, true);
    assert(monitorNotifyAll(obj, self));
    assert(monitorExit(obj, self));
    foreach (waiter; waiters)
        waiter.join();
    assert(atomicLoad(woken) == count && monitorsInUse() == 0);
}
