// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent.locks.LockSupport.
module flint.java.util.concurrent.locks.lock_support_test;

import core.atomic : atomicLoad, atomicStore;
import flint.engine.aot.any : Any;
import flint.engine.aot.clock : currentTimeMillis;
import flint.java.lang : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.locks.locksupport : LockSupport;

@safe:

private long nanoNow() nothrow @nogc
{
    import flint.conc : Deadline;

    return Deadline.afterMillis(0).monotonicNanoseconds;
}

@("LockSupport: unpark before park leaves one permit that the next park consumes")
unittest
{
    auto self = Thread.currentThread();
    LockSupport.unpark(self);
    LockSupport.unpark(self);
    LockSupport.park();
    // The permit is gone: a short timed park now waits out its timeout.
    const start = nanoNow();
    while (nanoNow() - start < 2_000_000)
        LockSupport.parkNanos(2_000_000);
    assert(nanoNow() - start >= 2_000_000);
}

@("LockSupport: unpark(null) does nothing, getBlocker(null) throws NullPointerException")
unittest
{
    LockSupport.unpark(null);
    bool threw;
    try
        LockSupport.getBlocker(null);
    catch (NullPointerException)
        threw = true;
    assert(threw);
}

@("LockSupport: a nonpositive parkNanos and an elapsed parkUntil return at once")
unittest
{
    const start = nanoNow();
    LockSupport.parkNanos(0);
    LockSupport.parkNanos(-1);
    LockSupport.parkNanos(Any.of(new Object), long.min);
    LockSupport.parkUntil(0);
    LockSupport.parkUntil(currentTimeMillis() - 1000);
    assert(nanoNow() - start < 1_000_000_000L, "none of these parks waits");
}

@("LockSupport: parkUntil waits until the wall-clock deadline")
unittest
{
    const deadline = currentTimeMillis() + 5;
    while (currentTimeMillis() < deadline)
        LockSupport.parkUntil(deadline);
    assert(currentTimeMillis() >= deadline);
}

@("LockSupport: an interrupted thread's park returns at once and keeps the interrupt status")
unittest
{
    auto self = Thread.currentThread();
    self.interrupt();
    LockSupport.park();
    LockSupport.parkNanos(long.max);
    assert(Thread.interrupted(), "park must not clear the interrupt status");
}

@("LockSupport: the blocker is set while parked and cleared after, and setCurrentBlocker sets it")
unittest
{
    auto self = Thread.currentThread();
    auto lockObject = new Object;
    assert(LockSupport.getBlocker(self).isNull());
    LockSupport.setCurrentBlocker(Any.of(lockObject));
    assert(LockSupport.getBlocker(self).asObject() is lockObject);
    LockSupport.setCurrentBlocker(Any.init);
    LockSupport.unpark(self);
    LockSupport.park(Any.of(lockObject));
    assert(LockSupport.getBlocker(self).isNull(), "park(blocker) clears the blocker on return");
}

private final class Waiter : Runnable
{
    shared bool ready;
    shared bool released;
    shared bool done;
    Object blocker;
    Object seenBlocker;

    this()
    {
        blocker = new Object;
    }

    void run()
    {
        atomicStore(ready, true);
        while (!atomicLoad(released))
            LockSupport.park(Any.of(blocker));
        atomicStore(done, true);
    }
}

@("LockSupport: another thread's unpark ends park, and getBlocker sees the parked thread's blocker")
unittest
{
    auto waiter = new Waiter;
    auto thread = new Thread(waiter);
    thread.start();
    while (!atomicLoad(waiter.ready))
        Thread.sleep(1);
    // Wait until the thread is parked on its blocker, then release it.
    const start = currentTimeMillis();
    while (LockSupport.getBlocker(thread).isNull() && currentTimeMillis() - start < 5000)
        Thread.sleep(1);
    assert(LockSupport.getBlocker(thread).asObject() is waiter.blocker);
    atomicStore(waiter.released, true);
    LockSupport.unpark(thread);
    thread.join();
    assert(atomicLoad(waiter.done));
    assert(LockSupport.getBlocker(thread).isNull());
}

private final class Sleeper : Runnable
{
    shared bool parked;
    shared bool returned;
    shared bool interrupted;

    void run()
    {
        atomicStore(parked, true);
        // Untimed: only the interrupt can end it.
        while (!Thread.currentThread().isInterrupted())
            LockSupport.park();
        atomicStore(interrupted, Thread.currentThread().isInterrupted());
        atomicStore(returned, true);
    }
}

@("LockSupport: Thread.interrupt ends an untimed park on another thread")
unittest
{
    auto sleeper = new Sleeper;
    auto thread = new Thread(sleeper);
    thread.start();
    while (!atomicLoad(sleeper.parked))
        Thread.sleep(1);
    Thread.sleep(2);
    thread.interrupt();
    thread.join();
    assert(atomicLoad(sleeper.returned) && atomicLoad(sleeper.interrupted));
}
