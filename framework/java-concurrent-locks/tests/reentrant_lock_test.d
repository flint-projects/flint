// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original tests written from the Java SE 21 specification of java.util.concurrent.locks.ReentrantLock.
module flint.java.util.concurrent.locks.reentrant_lock_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang : IllegalArgumentException, IllegalMonitorStateException, NullPointerException;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.locks.contracts : Condition;
import flint.java.util.concurrent.locks.reentrantlock : ReentrantLock;

@safe:

private bool throws(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E)
        return true;
    return false;
}

@("ReentrantLock: holds nest, and only the owner unlocks")
unittest
{
    auto lock = new ReentrantLock;
    assert(!lock.isFair() && new ReentrantLock(true).isFair());
    assert(!lock.isLocked() && lock.getHoldCount() == 0);
    lock.lock();
    assert(lock.tryLock());
    assert(lock.isLocked() && lock.isHeldByCurrentThread() && lock.getHoldCount() == 2);
    lock.unlock();
    lock.unlock();
    assert(!lock.isLocked());
    assert(throws!IllegalMonitorStateException(() => lock.unlock()));
    assert(throws!NullPointerException(() { lock.hasQueuedThread(null); }));
}

@("ReentrantLock: Condition methods need the lock, and a foreign condition is rejected")
unittest
{
    auto lock = new ReentrantLock;
    auto condition = lock.newCondition();
    assert(throws!IllegalMonitorStateException(() => condition.signal()));
    assert(throws!IllegalMonitorStateException(() => condition.await()));
    assert(throws!IllegalMonitorStateException(() { lock.hasWaiters(condition); }));
    lock.lock();
    assert(!lock.hasWaiters(condition) && lock.getWaitQueueLength(condition) == 0);
    assert(throws!IllegalArgumentException(() { lock.hasWaiters(new ReentrantLock().newCondition()); }));
    // A timed wait nobody signals times out and keeps the lock.
    assert(!condition.await(2, TimeUnit.MILLISECONDS));
    assert(condition.awaitNanos(-1) == 0 && lock.isHeldByCurrentThread());
    lock.unlock();
}

@("ReentrantLock: an interrupted thread's lockInterruptibly and await throw and clear the status")
unittest
{
    auto lock = new ReentrantLock;
    Thread.currentThread().interrupt();
    assert(throws!InterruptedException(() => lock.lockInterruptibly()));
    assert(!Thread.currentThread().isInterrupted());
    lock.lock();
    auto condition = lock.newCondition();
    Thread.currentThread().interrupt();
    assert(throws!InterruptedException(() => condition.await()));
    assert(!Thread.interrupted() && lock.getHoldCount() == 1);
    lock.unlock();
}

private final class Holder : Runnable
{
    ReentrantLock lock;
    shared bool held, release, timedOut, done;

    this(ReentrantLock lock)
    {
        this.lock = lock;
    }

    void run()
    {
        lock.lock();
        atomicStore(held, true);
        while (!atomicLoad(release))
            Thread.sleep(1);
        lock.unlock();
        atomicStore(done, true);
    }
}

@("ReentrantLock: another thread's hold makes tryLock fail and a timed tryLock time out, then the lock is taken")
unittest
{
    auto lock = new ReentrantLock;
    auto holder = new Holder(lock);
    auto thread = new Thread(holder);
    thread.start();
    while (!atomicLoad(holder.held))
        Thread.sleep(1);
    assert(lock.isLocked() && !lock.isHeldByCurrentThread());
    assert(!lock.tryLock());
    assert(!lock.tryLock(2, TimeUnit.MILLISECONDS));
    atomicStore(holder.release, true);
    assert(lock.tryLock(5, TimeUnit.SECONDS));
    lock.unlock();
    thread.join();
}

private final class Waiter : Runnable
{
    ReentrantLock lock;
    Condition ready;
    shared bool go, finished;
    shared int waiting;

    this(ReentrantLock lock, Condition ready)
    {
        this.lock = lock;
        this.ready = ready;
    }

    void run()
    {
        lock.lock();
        atomicOp!"+="(waiting, 1);
        while (!atomicLoad(go))
            ready.await();
        lock.unlock();
        atomicStore(finished, true);
    }
}

@("ReentrantLock: await releases the lock and signalAll wakes the waiters, who reacquire it")
unittest
{
    auto lock = new ReentrantLock;
    auto ready = lock.newCondition();
    auto first = new Waiter(lock, ready), second = new Waiter(lock, ready);
    auto a = new Thread(first), b = new Thread(second);
    a.start();
    b.start();
    for (;;)
    {
        lock.lock();
        const parked = lock.getWaitQueueLength(ready);
        if (parked == 2)
            break;
        lock.unlock();
        Thread.sleep(1);
    }
    assert(lock.hasWaiters(ready));
    atomicStore(first.go, true);
    atomicStore(second.go, true);
    ready.signalAll();
    lock.unlock();
    a.join();
    b.join();
    assert(atomicLoad(first.finished) && atomicLoad(second.finished) && !lock.isLocked());
}

private final class Blocked : Runnable
{
    ReentrantLock lock;
    shared bool interrupted;

    this(ReentrantLock lock)
    {
        this.lock = lock;
    }

    void run()
    {
        try
            lock.lockInterruptibly();
        catch (InterruptedException)
        {
            atomicStore(interrupted, true);
            return;
        }
        lock.unlock();
    }
}

@("ReentrantLock: interrupting a thread queued in lockInterruptibly ends its wait")
unittest
{
    auto lock = new ReentrantLock;
    lock.lock();
    auto blocked = new Blocked(lock);
    auto thread = new Thread(blocked);
    thread.start();
    while (!lock.hasQueuedThread(thread))
        Thread.sleep(1);
    assert(lock.getQueueLength() == 1);
    thread.interrupt();
    thread.join();
    assert(atomicLoad(blocked.interrupted) && !lock.hasQueuedThreads());
    lock.unlock();
}
