/++
Daemon threads that nobody joins and that never overlap process exit (`flint.conc.threadexit`). The thread starts
outside druntime, registers itself and runs its module thread-local constructors inside a transition, runs its entry,
then unregisters inside another transition. It counts as a running daemon thread from its start until its entry
returns. Process exit therefore never waits for it, and never finds it half registered; once the process is exiting it
parks instead of tearing down.
+/
module flint.conc.sys.daemon;

import core.atomic : atomicLoad, atomicStore;
import core.gc.gcinterface : GC;
import flint.arena : Error, Status;
import flint.conc.threadexit : enterTransition, leaveTransition, markDaemonThread, parkUntilExit,
    startRunning, stopRunning;

@safe:

// The launch record crosses to the new thread in C memory. `entry` stays reachable through the starter's frame
// until the thread has registered with druntime and set `started`, so the collector never loses it.
private struct Launch
{
    void delegate() @safe nothrow entry;
    shared uint started;

    void run() nothrow
    {
        runDaemon(&this);
    }
}

/// Start `entry` on a new daemon thread and return once that thread is registered with druntime and has begun
/// `entry`. Fails once the process is exiting.
// SAFETY: `launch` lives in this frame until the new thread sets `started`, after which the thread uses only its
// own copy of `entry`; createLowLevelThread copies the delegate it is given before returning.
@trusted package(flint) Error startDaemon(void delegate() @safe nothrow entry)
{
    import core.thread.osthread : createLowLevelThread;
    import core.thread.types : ThreadID;
    import flint.conc.park : park;

    if (entry is null)
        return Error(Status.invalidArgument, "missing daemon entry");
    if (!enterTransition())
        return Error(Status.unavailable, "the process is exiting");
    startRunning();
    Launch launch;
    launch.entry = entry;
    const id = createLowLevelThread(&launch.run);
    if (id == ThreadID.init)
    {
        stopRunning();
        leaveTransition();
        return Error(Status.resourceExhausted, "could not start a daemon thread");
    }
    while (atomicLoad(launch.started) == 0)
        park(launch.started, 0, long.max);
    return Error.init;
}

// The new thread's body: register, run, unregister, each registration step inside a transition. The starter's
// transition covers start-up; this thread ends it.
// SAFETY: `launch` is the starter's record, read before `started` releases it and never touched afterwards; the
// thread detaches itself, so no one joins it, and it calls thread_detachThis only after its own last GC use.
@trusted private void runDaemon(scope Launch* launch) nothrow
{
    import core.thread.osthread : Thread, thread_attachThis;
    import core.thread.threadbase : thread_detachThis;
    import flint.conc.park : wakeAll;

    version (Posix)
    {
        import core.sys.posix.pthread : pthread_detach, pthread_self;

        pthread_detach(pthread_self());
    }
    auto entry = launch.entry;
    try
    {
        thread_attachThis();
        rt_moduleTlsCtor();
    }
    catch (Exception)
        assert(0, "a daemon thread could not join the D runtime");
    markDaemonThread();
    atomicStore(launch.started, 1u);
    wakeAll(launch.started);
    leaveTransition();

    entry();
    entry = null;

    stopRunning();
    if (!enterTransition())
        parkUntilExit();
    try
        rt_moduleTlsDtor();
    catch (Exception)
    {
    }
    gc_getProxy().cleanupThread(Thread.getThis());
    thread_detachThis();
    leaveTransition();
}

private extern (C) void rt_moduleTlsCtor();
private extern (C) void rt_moduleTlsDtor();
/// druntime's current collector (core.internal.gc.proxy).
private extern (C) GC gc_getProxy() nothrow @nogc;
