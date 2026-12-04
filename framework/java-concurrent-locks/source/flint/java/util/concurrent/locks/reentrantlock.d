// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's `java.util.concurrent.locks.ReentrantLock` and its `Condition`, written for Flint from the Java SE 21
specification on the `flint.conc.parklock` engine (the porter still refuses OpenJDK's AQS-based class).

A logical thread is a reactor task fiber or a native thread; a fiber that waits suspends without blocking its
worker. Ownership passes to the longest waiter on unlock, so every lock is fair in fact; `isFair` reports the
constructor's choice, and an untimed `tryLock` takes the lock only when nobody holds or waits for it.
+/
module flint.java.util.concurrent.locks.reentrantlock;

import flint.conc.parker : Parker;
import flint.conc.parklock : Abandon, monotonicNow, newCondition, newParkLock, ParkCondition, ParkLock, Waited;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.locks.contracts : Condition, Lock;
import flint.java.util.concurrent.locks.internal.parking : currentParker, parkerOf, waitInterruptibly;
import flint.java.util.date : Date;

@safe:

/// Java's `ReentrantLock`.
class ReentrantLock : Lock
{
    private ParkLock engine;
    private bool fair;

    /// A lock (Java's default nonfair choice; see the module note).
    this()
    {
        this(false);
    }

    /// A lock with Java's fairness choice.
    this(bool fair)
    {
        engine = newParkLock();
        this.fair = fair;
    }

    /// Take the lock, waiting as long as needed; interrupts do not end the wait.
    void lock()
    {
        engine.lock(currentParker(), long.max, null);
    }

    /// Take the lock unless the calling thread is interrupted first; then throw `InterruptedException` after
    /// clearing the interrupt status.
    void lockInterruptibly()
    {
        throwIfInterrupted();
        if (lockUntil(long.max) == Waited.abandoned)
            throwInterrupted();
    }

    /// Take the lock if it is free and nobody waits for it, or the caller already holds it.
    bool tryLock()
    {
        return engine.tryLock(currentParker());
    }

    /// Take the lock within `time` of `unit`; false on timeout, `InterruptedException` on interrupt.
    bool tryLock(long time, TimeUnit unit)
    {
        throwIfInterrupted();
        const outcome = lockUntil(deadlineAfter(toNanos(unit, time)));
        if (outcome == Waited.abandoned)
            throwInterrupted();
        return outcome == Waited.acquired;
    }

    /// Release one hold; `IllegalMonitorStateException` when the caller does not hold the lock.
    void unlock()
    {
        if (!engine.unlock(currentParker()))
            throwIllegalMonitorState();
    }

    /// A new condition of this lock.
    Condition newCondition()
    {
        return new ConditionObject(this);
    }

    /// The calling thread's hold count; zero when it does not hold the lock.
    int getHoldCount()
    {
        return cast(int) engine.holdCount(currentParker());
    }

    /// Whether the calling thread holds the lock.
    bool isHeldByCurrentThread()
    {
        return engine.heldBy(currentParker());
    }

    /// Whether any thread holds the lock.
    bool isLocked() nothrow @nogc
    {
        return engine.locked();
    }

    /// The fairness the constructor chose.
    final bool isFair() const pure nothrow @nogc
    {
        return fair;
    }

    /// Whether any thread waits for the lock.
    final bool hasQueuedThreads() nothrow @nogc
    {
        return engine.queueLength() != 0;
    }

    /// Whether `thread` waits for the lock; `NullPointerException` for null.
    final bool hasQueuedThread(Thread thread)
    {
        if (thread is null)
            throwNullPointer();
        return engine.queues(parkerOf(thread));
    }

    /// How many threads wait for the lock.
    final int getQueueLength() nothrow @nogc
    {
        return cast(int) engine.queueLength();
    }

    /// Whether any thread waits on `condition`, which must belong to this lock and be held by the caller.
    bool hasWaiters(Condition condition)
    {
        return waitQueueLength(condition) > 0;
    }

    /// How many threads wait on `condition`, which must belong to this lock and be held by the caller.
    int getWaitQueueLength(Condition condition)
    {
        return cast(int) waitQueueLength(condition);
    }

    // An interruptible wait for the lock until the monotonic `deadline`.
    private Waited lockUntil(long deadline)
    {
        auto e = engine;
        Waited wait(Parker self, scope Abandon abandon) nothrow @nogc
        {
            return e.lock(self, deadline, abandon);
        }

        return waitInterruptibly(true, &wait);
    }

    private long waitQueueLength(Condition condition)
    {
        if (condition is null)
            throwNullPointer();
        auto owned = cast(ConditionObject) condition;
        if (owned is null || owned.lock !is this)
            throwIllegalArgument();
        const count = owned.engine.waiters(currentParker());
        if (count < 0)
            throwIllegalMonitorState();
        return count;
    }
}

/// Java's `AbstractQueuedSynchronizer.ConditionObject` for a `ReentrantLock`.
private final class ConditionObject : Condition
{
    private ReentrantLock lock;
    private ParkCondition engine;

    this(ReentrantLock lock)
    {
        this.lock = lock;
        engine = newCondition(lock.engine);
    }

    void await()
    {
        throwIfInterrupted();
        if (awaitUntilNanos(long.max, true) == Waited.abandoned)
            throwInterrupted();
    }

    void awaitUninterruptibly()
    {
        awaitUntilNanos(long.max, false);
    }

    long awaitNanos(long nanosTimeout)
    {
        throwIfInterrupted();
        const deadline = deadlineAfter(nanosTimeout);
        if (awaitUntilNanos(deadline, true) == Waited.abandoned)
            throwInterrupted();
        const left = deadline - monotonicNow();
        return left > 0 ? left : 0;
    }

    bool await(long time, TimeUnit unit)
    {
        return awaitNanos(toNanos(unit, time)) > 0;
    }

    bool awaitUntil(Date deadline)
    {
        import flint.engine.aot.clock : currentTimeMillis;

        if (deadline is null)
            throwNullPointer();
        throwIfInterrupted();
        const millis = deadline.getTime() - currentTimeMillis();
        const outcome = awaitUntilNanos(deadlineAfter(millis > long.max / 1_000_000 ? long.max : millis * 1_000_000),
                true);
        if (outcome == Waited.abandoned)
            throwInterrupted();
        return outcome == Waited.acquired;
    }

    void signal()
    {
        if (!engine.signal(currentParker()))
            throwIllegalMonitorState();
    }

    void signalAll()
    {
        if (!engine.signalAll(currentParker()))
            throwIllegalMonitorState();
    }

    private Waited awaitUntilNanos(long deadline, bool interruptible)
    {
        auto e = engine;
        const outcome = waitInterruptibly(interruptible, (Parker self,
                scope Abandon abandon) => e.await(self, deadline, abandon));
        if (outcome == Waited.notOwner)
            throwIllegalMonitorState();
        return outcome;
    }
}

// A monotonic deadline `nanos` from now: already passed for a nonpositive timeout, saturated near `long.max`.
private long deadlineAfter(long nanos) nothrow @nogc
{
    const now = monotonicNow();
    if (nanos <= 0)
        return now;
    return nanos >= long.max - 1 - now ? long.max - 1 : now + nanos;
}

private void throwIfInterrupted()
{
    if (Thread.interrupted())
        throwInterrupted();
}

private noreturn throwInterrupted()
{
    pragma(inline, false);
    import flint.java.lang.interruptedexception : InterruptedException;

    throw new InterruptedException();
}

private noreturn throwIllegalMonitorState()
{
    pragma(inline, false);
    import flint.java.lang.illegalmonitorstateexception : IllegalMonitorStateException;

    throw new IllegalMonitorStateException();
}

private noreturn throwIllegalArgument()
{
    pragma(inline, false);
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException("not owner");
}

private noreturn throwNullPointer()
{
    pragma(inline, false);
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException();
}
