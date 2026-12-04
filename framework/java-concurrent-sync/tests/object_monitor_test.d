// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of Object.wait, notify, notifyAll and synchronized.
module flint.java.util.concurrent.locks.object_monitor_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.engine.aot.clock : currentTimeMillis;
import flint.java.lang : NullPointerException;
import flint.java.lang.illegalmonitorstateexception : IllegalMonitorStateException;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.locks.internal.monitor : enterSynchronized, exitSynchronized,
    holdsMonitor, objectNotify, objectNotifyAll, objectWait;

@safe:

// The message of the exception `action` throws, which must be an `E`; null when it throws nothing.
private string thrown(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E e)
        return e.getMessage() is null ? "" : e.getMessage();
    return null;
}

@("Object monitors: wait, notify, notifyAll and monitorexit without the monitor throw IllegalMonitorStateException")
unittest
{
    auto obj = new Object;
    enum notOwner = "current thread is not owner";
    assert(thrown!IllegalMonitorStateException(() => objectWait(obj, 0)) == notOwner);
    assert(thrown!IllegalMonitorStateException(() => objectWait(obj, 5, 10)) == notOwner);
    assert(thrown!IllegalMonitorStateException(() => objectNotify(obj)) == notOwner);
    assert(thrown!IllegalMonitorStateException(() => objectNotifyAll(obj)) == notOwner);
    assert(thrown!IllegalMonitorStateException(() => exitSynchronized(obj)) == notOwner);
    assert(!holdsMonitor(obj));
}

@("Object monitors: a null object throws NullPointerException before any argument check")
unittest
{
    assert(thrown!NullPointerException(() => enterSynchronized(null)) !is null);
    assert(thrown!NullPointerException(() => exitSynchronized(null)) !is null);
    assert(thrown!NullPointerException(() => objectWait(null, -1)) !is null);
    assert(thrown!NullPointerException(() => objectWait(null, 0, -1)) !is null);
    assert(thrown!NullPointerException(() => objectNotify(null)) !is null);
    assert(thrown!NullPointerException(() => objectNotifyAll(null)) !is null);
    assert(thrown!NullPointerException(() { holdsMonitor(null); }) !is null);
}

@("Object monitors: wait's argument checks come before the owner check, with Java's messages")
unittest
{
    auto obj = new Object;
    assert(thrown!IllegalArgumentException(() => objectWait(obj, -1)) == "timeout value is negative");
    assert(thrown!IllegalArgumentException(() => objectWait(obj, -1, 0)) == "timeout value is negative");
    assert(thrown!IllegalArgumentException(() => objectWait(obj, 0, -1)) == "nanosecond timeout value out of range");
    assert(thrown!IllegalArgumentException(() => objectWait(obj, 0,
            1_000_000)) == "nanosecond timeout value out of range");
}

@("Object monitors: synchronized nests, holdsLock follows it, and a timed wait returns holding the monitor")
unittest
{
    auto obj = new Object;
    enterSynchronized(obj);
    enterSynchronized(obj);
    assert(holdsMonitor(obj));
    const start = currentTimeMillis();
    objectWait(obj, 3);
    objectWait(obj, 0, 1);
    assert(currentTimeMillis() - start >= 3 && holdsMonitor(obj));
    exitSynchronized(obj);
    assert(holdsMonitor(obj), "the inner exit leaves the outer hold");
    exitSynchronized(obj);
    assert(!holdsMonitor(obj));
    assert(thrown!IllegalMonitorStateException(() => exitSynchronized(obj)) !is null);
}

@("Object monitors: an interrupted owner's wait throws InterruptedException at once and clears the status")
unittest
{
    auto obj = new Object;
    enterSynchronized(obj);
    Thread.currentThread().interrupt();
    const start = currentTimeMillis();
    assert(thrown!InterruptedException(() => objectWait(obj, 0)) !is null);
    assert(!Thread.interrupted(), "the interrupt status is cleared");
    assert(holdsMonitor(obj) && currentTimeMillis() - start < 5000);
    exitSynchronized(obj);
    // Without the monitor the owner check comes first and the interrupt status stays.
    Thread.currentThread().interrupt();
    assert(thrown!IllegalMonitorStateException(() => objectWait(obj, 0)) !is null);
    assert(Thread.interrupted());
}

// A one-slot buffer guarded by its own monitor, as a Java class with synchronized put and take writes it.
private final class Slot
{
    private int value;
    private bool full;

    void put(int v)
    {
        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        while (full)
            objectWait(this, 0);
        value = v;
        full = true;
        objectNotifyAll(this);
    }

    int take()
    {
        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        while (!full)
            objectWait(this, 0);
        full = false;
        objectNotifyAll(this);
        return value;
    }
}

private final class Producer : Runnable
{
    Slot slot;
    int count;

    this(Slot slot, int count)
    {
        this.slot = slot;
        this.count = count;
    }

    void run()
    {
        foreach (i; 1 .. count + 1)
            slot.put(i);
    }
}

@("Object monitors: a producer thread and a consumer hand 2,000 values over through wait and notifyAll")
unittest
{
    enum count = 2_000;
    auto slot = new Slot;
    auto producer = new Thread(new Producer(slot, count));
    producer.start();
    long sum;
    foreach (i; 1 .. count + 1)
    {
        const v = slot.take();
        assert(v == i, "values arrive in order, each once");
        sum += v;
    }
    producer.join();
    assert(sum == cast(long) count * (count + 1) / 2);
}

private final class Waiter : Runnable
{
    Object monitor;
    shared bool waiting;
    shared bool interrupted;
    shared bool heldAfter;

    this(Object monitor)
    {
        this.monitor = monitor;
    }

    void run()
    {
        enterSynchronized(monitor);
        scope (exit)
            exitSynchronized(monitor);
        atomicStore(waiting, true);
        try
            objectWait(monitor, 0);
        catch (InterruptedException)
        {
            atomicStore(interrupted, !Thread.currentThread().isInterrupted());
            atomicStore(heldAfter, holdsMonitor(monitor));
        }
    }
}

@("Object monitors: Thread.interrupt ends an untimed wait with InterruptedException, holding the monitor again")
unittest
{
    auto monitor = new Object;
    auto waiter = new Waiter(monitor);
    auto thread = new Thread(waiter);
    thread.start();
    while (!atomicLoad(waiter.waiting))
        Thread.sleep(1);
    // The waiter released the monitor when it began waiting: this enter only returns then.
    enterSynchronized(monitor);
    thread.interrupt();
    Thread.sleep(2);
    assert(!atomicLoad(waiter.interrupted), "the waiter cannot return while this thread holds the monitor");
    exitSynchronized(monitor);
    thread.join();
    assert(atomicLoad(waiter.interrupted), "InterruptedException, with the status cleared");
    assert(atomicLoad(waiter.heldAfter));
}

private final class Group
{
    Object monitor;
    shared int ready, woken;
    shared bool go;

    this()
    {
        monitor = new Object;
    }
}

private final class Counted : Runnable
{
    Group group;

    this(Group group)
    {
        this.group = group;
    }

    void run()
    {
        enterSynchronized(group.monitor);
        scope (exit)
            exitSynchronized(group.monitor);
        atomicOp!"+="(group.ready, 1);
        while (!atomicLoad(group.go))
            objectWait(group.monitor, 0);
        atomicOp!"+="(group.woken, 1);
    }
}

@("Object monitors: notifyAll wakes all three waiting threads")
unittest
{
    auto group = new Group;
    Thread[3] threads;
    foreach (ref thread; threads)
    {
        thread = new Thread(new Counted(group));
        thread.start();
    }
    while (atomicLoad(group.ready) != 3)
        Thread.sleep(1);
    enterSynchronized(group.monitor);
    atomicStore(group.go, true);
    objectNotifyAll(group.monitor);
    exitSynchronized(group.monitor);
    foreach (thread; threads)
        thread.join();
    assert(atomicLoad(group.woken) == 3);
}
