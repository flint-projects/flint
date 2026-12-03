/++
Process exit and the daemon threads nobody joins. druntime's termination (module destructors, the final collection,
then the collector's destruction, which unmaps the heap) must not overlap a thread that is inside druntime's
per-thread start-up or teardown, or that still runs D code: such a thread crashes, as background workers did before
`flint.conc.Background` joined them.

A daemon thread (`startDaemonThread`) counts as running except while it waits in a wait that brackets itself with
`beginDaemonWait` and `endDaemonWait`, and it brackets its start-up and teardown with transitions. `settleThreads`
marks the process as exiting, refuses new transitions and waits, for a bounded time, until no transition is in flight
and no daemon thread runs. From then on a daemon thread whose wait ends, or that reaches its teardown, parks in
`parkUntilExit` instead of touching the runtime again; the process ends around it, as Java's does around its daemon
threads. This module's destructor settles on a normal return from `main`, after druntime joined every non-daemon
thread; an explicit exit (`flint.os.shutdown`) settles before it leaves.

Limit: a daemon thread still running D code outside such a wait when the bound passes (one second by default) is not
stopped, and may crash once druntime destroys the collector.
+/
module flint.conc.threadexit;

import core.atomic : atomicLoad, atomicOp, cas;
import flint.arena : Error;

@safe:

// The high bit marks the process as exiting; the low bits count transitions in flight.
private enum uint exitingBit = 1u << 31;
private shared uint transitions;
// Daemon threads started and not waiting in a bracketed wait.
private shared uint runningDaemons;
// Never changes: `parkUntilExit` sleeps on it.
private shared uint forever;
// Whether the calling thread is a daemon thread `startDaemonThread` started.
private bool daemonThread;

/// Start `entry` on a new daemon thread: druntime never waits for it at exit, and it never overlaps the exit (see
/// the module comment). Returns once the thread is registered with druntime and has begun `entry`; fails once the
/// process is exiting or when no thread can be created.
Error startDaemonThread(void delegate() @safe nothrow entry)
{
    import flint.conc.sys.daemon : startDaemon;

    return startDaemon(entry);
}

/// Whether the calling thread is a daemon thread `startDaemonThread` started.
bool isDaemonThread() nothrow @nogc
{
    return daemonThread;
}

/// A daemon thread is about to wait: it no longer runs D code until `endDaemonWait`. Does nothing on other threads.
void beginDaemonWait() nothrow @nogc
{
    if (daemonThread)
        stopRunning();
}

/// A daemon thread's wait ended. Once the process is exiting the thread parks here for good instead of running on.
/// Does nothing on other threads.
void endDaemonWait() nothrow @nogc
{
    if (!daemonThread)
        return;
    if (processExiting())
        parkUntilExit();
    atomicOp!"+="(runningDaemons, 1u);
    if (processExiting())
    {
        stopRunning();
        parkUntilExit();
    }
}

/// Begin a start-up or teardown that must not overlap process exit. False once the process is exiting: the caller
/// must not start or tear down a runtime thread then.
bool enterTransition() nothrow @nogc
{
    for (;;)
    {
        const seen = atomicLoad(transitions);
        if (seen & exitingBit)
            return false;
        if (cas(&transitions, seen, seen + 1))
            return true;
    }
}

/// End a transition `enterTransition` admitted.
void leaveTransition() nothrow @nogc
{
    atomicOp!"-="(transitions, 1u);
}

/// Whether `settleThreads` has begun: the process is exiting and only its exit path should keep running.
bool processExiting() nothrow @nogc
{
    return (atomicLoad(transitions) & exitingBit) != 0;
}

/// Mark the process as exiting and wait, at most `timeoutNanos`, until no transition is in flight and no daemon
/// thread runs. Idempotent; returns whether both hold.
bool settleThreads(long timeoutNanos = 1_000_000_000) nothrow @nogc
{
    import flint.conc.park : park;
    import flint.conc.parklock : monotonicNow;

    atomicOp!"|="(transitions, exitingBit);
    const started = monotonicNow();
    for (;;)
    {
        if (atomicLoad(transitions) == exitingBit && atomicLoad(runningDaemons) == 0)
            return true;
        const left = timeoutNanos - (monotonicNow() - started);
        if (left <= 0)
            return false;
        park(forever, 0, left < 1_000_000 ? left : 1_000_000);
    }
}

/// Sleep the calling thread until the process ends. For a daemon thread that finds the process exiting.
noreturn parkUntilExit() nothrow @nogc
{
    import flint.conc.park : park;

    for (;;)
        park(forever, 0, long.max);
}

/// A daemon thread is starting: it counts as running from now on. For `flint.conc.sys.daemon`.
package(flint.conc) void startRunning() nothrow @nogc
{
    atomicOp!"+="(runningDaemons, 1u);
}

/// The calling daemon thread no longer runs D code. For `flint.conc.sys.daemon` and `beginDaemonWait`.
package(flint.conc) void stopRunning() nothrow @nogc
{
    atomicOp!"-="(runningDaemons, 1u);
}

/// Mark the calling thread as a daemon thread. For `flint.conc.sys.daemon`, once the thread runs its entry.
package(flint.conc) void markDaemonThread() nothrow @nogc
{
    daemonThread = true;
}

shared static ~this() nothrow @nogc
{
    cast(void) settleThreads();
}

@("threadexit: transitions count in and out while the process runs; waits do nothing off daemon threads")
unittest
{
    assert(!processExiting());
    assert(enterTransition());
    assert(enterTransition());
    leaveTransition();
    leaveTransition();
    assert(atomicLoad(transitions) == 0);
    assert(!isDaemonThread());
    const running = atomicLoad(runningDaemons);
    beginDaemonWait();
    endDaemonWait();
    assert(atomicLoad(runningDaemons) == running);
}
