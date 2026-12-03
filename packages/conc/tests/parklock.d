module flint.conc.parklock_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import core.thread : Thread;
import core.time : dur;
import flint.conc : Deadline;
import flint.conc.parklock : ParkLock, ParkCondition, Waited;
import flint.conc.parker : Parker;

@safe:

@("ParkLock: reentrant holds, owner checks and tryLock")
unittest
{
    auto m = new ParkLock;
    auto a = new Parker, b = new Parker;
    assert(!m.locked() && m.tryLock(a) && m.tryLock(a));
    assert(m.heldBy(a) && m.holdCount(a) == 2 && m.holdCount(b) == 0);
    assert(!m.tryLock(b), "another thread cannot take a held lock");
    assert(!m.unlock(b), "only the owner unlocks");
    assert(m.unlock(a) && m.locked() && m.unlock(a) && !m.locked());
    assert(!m.unlock(a));
}

@("ParkLock: a timed lock times out and an abandoned lock leaves the queue")
unittest
{
    auto m = new ParkLock;
    auto a = new Parker, b = new Parker;
    assert(m.tryLock(a));
    const start = Deadline.afterMillis(0).monotonicNanoseconds;
    assert(m.lock(b, start + 2_000_000, null) == Waited.timedOut);
    assert(m.queueLength() == 0);
    b.unpark();
    assert(m.lock(b, long.max, () => true) == Waited.abandoned);
    assert(m.queueLength() == 0 && m.unlock(a) && !m.locked());
}

@("ParkLock: four threads increment a counter 20,000 times each under the lock")
@system unittest
{
    enum threads = 4, rounds = 20_000;
    auto m = new ParkLock;
    long counter;
    Thread[threads] workers;
    foreach (ref worker; workers)
    {
        worker = new Thread({
            auto self = new Parker;
            foreach (_; 0 .. rounds)
            {
                assert(m.lock(self, long.max, null) == Waited.acquired);
                ++counter;
                assert(m.unlock(self));
            }
        });
        worker.start();
    }
    foreach (worker; workers)
        worker.join();
    assert(counter == threads * rounds && !m.locked());
}

@("ParkCondition: await releases every hold, signal wakes the waiter, and the holds come back")
@system unittest
{
    auto m = new ParkLock;
    auto condition = new ParkCondition(m);
    auto self = new Parker;
    shared bool ready, waiting;
    assert(condition.await(self, long.max, null) == Waited.notOwner);
    auto other = new Thread({
        auto me = new Parker;
        while (!atomicLoad(waiting))
            Thread.sleep(dur!"usecs"(100));
        assert(m.lock(me, long.max, null) == Waited.acquired, "await released the lock");
        atomicStore(ready, true);
        assert(condition.waiters(me) == 1);
        assert(condition.signal(me));
        assert(m.unlock(me));
    });
    other.start();
    assert(m.tryLock(self));
    assert(m.tryLock(self), "a second hold nests");
    atomicStore(waiting, true);
    while (!atomicLoad(ready))
        assert(condition.await(self, long.max, null) == Waited.acquired);
    assert(m.holdCount(self) == 2, "await restores the hold count");
    other.join();
    assert(!condition.signal(new Parker), "only the owner signals");
    assert(condition.waiters(new Parker) == -1, "only the owner counts waiters");
    const start = Deadline.afterMillis(0).monotonicNanoseconds;
    assert(condition.await(self, start + 2_000_000, null) == Waited.timedOut);
    assert(m.holdCount(self) == 2 && condition.waiters(self) == 0);
    assert(m.unlock(self));
    assert(m.unlock(self), "the second hold releases too");
}

@("ParkCondition: signalAll wakes every waiter")
@system unittest
{
    enum count = 3;
    auto m = new ParkLock;
    auto condition = new ParkCondition(m);
    shared int parked, woken;
    shared bool go;
    Thread[count] waiters;
    foreach (ref waiter; waiters)
    {
        waiter = new Thread({
            auto me = new Parker;
            m.lock(me, long.max, null);
            atomicOp!"+="(parked, 1);
            while (!atomicLoad(go))
                condition.await(me, long.max, null);
            atomicOp!"+="(woken, 1);
            m.unlock(me);
        });
        waiter.start();
    }
    auto self = new Parker;
    for (;;)
    {
        m.lock(self, long.max, null);
        if (atomicLoad(parked) == count && condition.waiters(self) == count)
            break;
        m.unlock(self);
        Thread.sleep(dur!"usecs"(200));
    }
    atomicStore(go, true);
    assert(condition.signalAll(self));
    m.unlock(self);
    foreach (waiter; waiters)
        waiter.join();
    assert(atomicLoad(woken) == count);
}
