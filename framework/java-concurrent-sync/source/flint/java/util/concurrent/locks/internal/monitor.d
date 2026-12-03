// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Java's object monitors: the engine bindings under `Object.wait`, `notify` and `notifyAll`, and the entry and exit
of a `synchronized` block or method, on Flint's per-object monitor table (`flint.conc.monitor`).

The calling logical thread (a reactor task fiber or a native thread) is identified by its park permit
(`flint.java.util.concurrent.locks.internal.parking`), so a fiber that waits for a monitor, or waits on one,
suspends without blocking its worker. A wait installs the thread's interrupt wake, so `Thread.interrupt` ends it.
The exceptions and their order are HotSpot's (`ObjectSynchronizer::wait`, `ObjectMonitor::wait`/`notify`).

These monitors are not D's `synchronized` monitors: a body that waits or notifies must enter the object with
`enterSynchronized`, never with D's `synchronized` statement.
+/
module flint.java.util.concurrent.locks.internal.monitor;

import flint.conc.monitor : Entered, monitorEnter, monitorExit, monitorHeldBy, monitorNotify,
    monitorNotifyAll, monitorWait, reserveMonitor;
import flint.conc.parker : Parker;
import flint.conc.parklock : Abandon, monotonicNow, Waited;
import flint.java.util.concurrent.locks.internal.parking : currentParker, waitInterruptibly;

@safe:

/++
Enter `obj`'s monitor, as Java's `monitorenter` (the start of a `synchronized` block or method): wait without a time
limit until no other logical thread holds it; interrupts do not end the wait. `NullPointerException` for null.
+/
package(flint.java) void enterSynchronized(Object obj)
{
    if (obj is null)
        throwNullPointer();
    auto self = currentParker();
    while (monitorEnter(obj, self) == Entered.needsEntry)
        reserveMonitor(obj);
}

/// Leave `obj`'s monitor once, as Java's `monitorexit`. `IllegalMonitorStateException` when the calling thread does
/// not hold it, and `NullPointerException` for null.
package(flint.java) void exitSynchronized(Object obj)
{
    if (obj is null)
        throwNullPointer();
    if (!monitorExit(obj, currentParker()))
        throwNotOwner();
}

/// Java's `Thread.holdsLock(obj)`: whether the calling thread holds `obj`'s monitor. `NullPointerException` for null.
package(flint.java) bool holdsMonitor(Object obj)
{
    if (obj is null)
        throwNullPointer();
    return monitorHeldBy(obj, currentParker());
}

/++
Java's `obj.wait(timeoutMillis)` (`wait()` is `wait(0)`): release `obj`'s monitor, wait until another thread
notifies `obj`, the timeout passes (zero waits without a limit) or the thread is interrupted, then hold the monitor
again as many times as before. It may also return spuriously, as Java's may.

Throws, in Java's order: `NullPointerException` for a null `obj`; `IllegalArgumentException` "timeout value is negative"; `IllegalMonitorStateException`
"current thread is not owner"; `InterruptedException` when the thread is interrupted before the wait, or during it
without being notified first (clearing the interrupt status).
+/
package(flint.java) void objectWait(Object obj, long timeoutMillis)
{
    if (obj is null)
        throwNullPointer();
    if (timeoutMillis < 0)
        throwIllegalArgument("timeout value is negative");
    auto self = currentParker();
    if (!monitorHeldBy(obj, self))
        throwNotOwner();
    if (clearInterrupted())
        throwInterrupted();
    const deadline = deadlineAfterMillis(timeoutMillis);
    const outcome = waitInterruptibly(true, (Parker me, scope Abandon abandon) => monitorWait(obj,
            me, deadline, abandon));
    if (outcome == Waited.notOwner)
        throwNotOwner();
    // A notified wait returns normally even when the thread was interrupted meanwhile; the flag stays set.
    if (outcome != Waited.acquired && clearInterrupted())
        throwInterrupted();
}

/++
Java's `obj.wait(timeoutMillis, nanos)`: `wait(timeoutMillis)`, one millisecond longer when `nanos` is positive.
After the null check, `IllegalArgumentException` "timeout value is negative", or "nanosecond timeout value out of
range" for `nanos` outside 0 .. 999999, before anything else.
+/
package(flint.java) void objectWait(Object obj, long timeoutMillis, int nanos)
{
    if (obj is null)
        throwNullPointer();
    if (timeoutMillis < 0)
        throwIllegalArgument("timeout value is negative");
    if (nanos < 0 || nanos > 999_999)
        throwIllegalArgument("nanosecond timeout value out of range");
    if (nanos > 0 && timeoutMillis < long.max)
        timeoutMillis++;
    objectWait(obj, timeoutMillis);
}

/// Java's `obj.notify()`: wake one thread waiting on `obj`. `IllegalMonitorStateException` "current thread is not
/// owner" when the calling thread does not hold `obj`'s monitor.
package(flint.java) void objectNotify(Object obj)
{
    if (obj is null)
        throwNullPointer();
    if (!monitorNotify(obj, currentParker()))
        throwNotOwner();
}

/// Java's `obj.notifyAll()`: wake every thread waiting on `obj`. `IllegalMonitorStateException` "current thread is
/// not owner" when the calling thread does not hold `obj`'s monitor.
package(flint.java) void objectNotifyAll(Object obj)
{
    if (obj is null)
        throwNullPointer();
    if (!monitorNotifyAll(obj, currentParker()))
        throwNotOwner();
}

// A monotonic deadline `millis` from now; zero means none, as in Java's `wait`.
private long deadlineAfterMillis(long millis) nothrow @nogc
{
    if (millis == 0)
        return long.max;
    const now = monotonicNow();
    const limit = (long.max - 1 - now) / 1_000_000;
    return millis >= limit ? long.max - 1 : now + millis * 1_000_000;
}

private bool clearInterrupted()
{
    import flint.java.lang.thread : Thread;

    return Thread.interrupted();
}

private noreturn throwNotOwner()
{
    pragma(inline, false);
    import flint.java.lang.illegalmonitorstateexception : IllegalMonitorStateException;

    throw new IllegalMonitorStateException("current thread is not owner");
}

private noreturn throwIllegalArgument(string message)
{
    pragma(inline, false);
    import flint.java.lang.runtimeexception : IllegalArgumentException;

    throw new IllegalArgumentException(message);
}

private noreturn throwInterrupted()
{
    pragma(inline, false);
    import flint.java.lang.interruptedexception : InterruptedException;

    throw new InterruptedException();
}

private noreturn throwNullPointer()
{
    pragma(inline, false);
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException();
}
