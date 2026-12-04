// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The engine bindings under `LockSupport`: what OpenJDK's `Unsafe.park`/`unpark`, `VirtualThreads.park`/`unpark`
and the `Thread.parkBlocker` field accesses do, on Flint's park permit (`flint.conc.parker`).

Each logical thread (a reactor task fiber or a native thread) gets one `Parker` the first time it parks, is
unparked or has a blocker set, attached to its `Thread`; the parker also records the blocker. A park installs the thread's interrupt wake around the wait,
so `Thread.interrupt` unparks it. A task fiber's park suspends only the fiber (the reactor's park hook), so Java's
platform and virtual thread branches are one call here. Locks and monitors identify a logical thread by
`currentParker`, which on a task fiber is the task's own parker, not its `Thread`'s.
+/
module flint.java.util.concurrent.locks.internal.parking;

import flint.conc.parker : asParker, logicalParker, newParker, Parker, rememberThreadParker;
import flint.conc.parklock : Abandon, Waited;
import flint.engine.aot.any : Any;
import flint.java.lang.thread : InterruptSink, Thread;

@safe:

/// `thread`'s park permit, attached on first use. Allocates only the first time.
package(flint.java) Parker parkerOf(Thread thread) nothrow
{
    auto state = thread.state();
    auto attached = asParker(state.attachParking(null));
    return attached !is null ? attached : asParker(state.attachParking(newParker()));
}

// Bound one park of a thread whose interrupt wake could not be installed (another wait holds it), so it still
// observes an interrupt.
private enum long interruptPollNanos = 10_000_000L;

/++
Java's `Unsafe.park(isAbsolute, time)` for the calling logical thread: consume the permit, or wait for it.
`time` is a relative timeout in nanoseconds, zero meaning none, or with `isAbsolute` a deadline in milliseconds
since the epoch. Returns at once when the thread is interrupted, and may return spuriously.
+/
void parkCurrent(bool isAbsolute, long time)
{
    auto thread = Thread.currentThread();
    auto parker = parkerOf(thread);
    // HotSpot's order: an available permit is consumed first, then an interrupt or an elapsed time returns.
    if (parker.tryConsume())
        return;
    long nanos;
    if (isAbsolute)
    {
        import flint.engine.aot.clock : currentTimeMillis;

        const remaining = time - currentTimeMillis();
        if (time == 0 || remaining <= 0)
            return;
        nanos = remaining > long.max / 1_000_000 ? long.max : remaining * 1_000_000;
    }
    else if (time < 0)
        return;
    else
        nanos = time == 0 ? long.max : time;

    // The interrupt protocol of `ThreadState`: install the wake, check the flag, park, retire.
    auto state = thread.state();
    const token = state.install(InterruptSink(&parker.unpark));
    scope (exit)
        state.retire(token);
    if (state.isInterrupted())
        return;
    if (token == 0 && nanos > interruptPollNanos)
        nanos = interruptPollNanos;
    if (nanos == long.max)
        parker.park();
    else
        parker.parkNanos(nanos);
}

/// Java's `Unsafe.unpark(thread)`: make `thread`'s permit available, resuming it if it is parked.
void unparkThread(Thread thread) nothrow
{
    parkerOf(thread).unpark();
}

/// Java's opaque read of `Thread.parkBlocker`.
Any blockerOf(Thread thread) nothrow
{
    string typeName;
    auto blocker = parkerOf(thread).attachment(typeName);
    return blocker is null ? Any.init : Any.ofObject(blocker, typeName);
}

/// Java's opaque write of `Thread.parkBlocker`. The blocker is recorded when it is an object reference, as every
/// JDK caller's `this` is; a primitive, string or struct blocker is recorded as null.
void setBlockerOf(Thread thread, Any blocker) nothrow
{
    Object value;
    if (!blocker.tryGet!Object(value))
        value = null;
    parkerOf(thread).attach(value, value is null ? null : blocker.typeName());
}

/++
The calling logical thread's lock identity and wait permit for `flint.conc.parklock` and `flint.conc.monitor`: the
monitors (B27), `ReentrantLock`, the fork-join and delay-scheduler locks. On a reactor task fiber it is the task's
own parker (`flint.conc.parker.taskParker`), so two fibers on one worker are two owners whether or not they share a
`Thread` object (without `flint:java-fiber`'s identity provider they do, and a shared parker let a second fiber
enter a monitor the first held, as its re-entry). Off a task it is the platform thread's parker, attached to its
`Thread`. HotSpot keeps the same split: a monitor's ParkEvent is not `LockSupport`'s Parker, which `unpark(Thread)`
addresses through the `Thread` (`parkCurrent`, `unparkThread` here). Allocates nothing once the slot or thread has
its parker, and after a platform thread's first call it is one thread-local load (`flint.conc.parker.logicalParker`).
+/
package(flint.java) Parker currentParker()
{
    if (auto known = logicalParker())
        return known;
    // A platform thread's first lock or wait: its Thread's parker, from then on one thread-local load away.
    auto own = parkerOf(Thread.currentThread());
    rememberThreadParker(own);
    return own;
}

/++
Run one `flint.conc.parklock` wait of the calling logical thread under Java's interrupt protocol: the thread's
interrupt wake unparks it, and the wait's abandon callback reads the interrupt flag when `interruptible`. Returns
the wait's outcome; `Waited.abandoned` means the thread was interrupted (the flag is still set).
+/
package(flint.java) Waited waitInterruptibly(bool interruptible, scope Waited delegate(Parker self,
        scope Abandon abandon) @safe nothrow @nogc wait)
{
    auto self = currentParker();
    if (!interruptible)
        return wait(self, null);
    auto thread = Thread.currentThread();
    auto state = thread.state();
    const token = state.install(InterruptSink(&self.unpark));
    scope (exit)
        state.retire(token);
    bool interrupted() nothrow @nogc
    {
        return state.isInterrupted();
    }

    return wait(self, &interrupted);
}
