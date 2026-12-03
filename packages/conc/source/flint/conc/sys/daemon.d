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
/// `entry`. Fails once the process is exiting. Collections stay off until then: thread_attachThis allocates the
/// thread's druntime object while the thread is not registered yet, so a concurrent collection would free it.
// SAFETY: `launch` lives in this frame until the new thread sets `started`, after which the thread uses only its own
// copy of `entry`; createLowLevelThread copies the delegate it is given before returning.
@trusted package(flint) Error startDaemon(void delegate() @safe nothrow entry)
{
    import core.memory : GC;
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
    GC.disable();
    scope (exit)
        GC.enable();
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

version (CRuntime_Glibc)
{
    /// Hold druntime's termination for `handler`, which glibc's `on_exit` calls with the exit status: one more
    /// `rt_init`, so the `rt_term` after `main` returns only drops that count and tears nothing down. The handler
    /// finishes the termination itself (`finishTermination`) or leaves at once (`leaveNow`). False when glibc can't
    /// register it.
    // SAFETY: rt_init only increments druntime's initialization count once the runtime is up (this runs from a
    // module constructor); on_exit stores a function pointer and a null argument.
    @trusted package(flint.conc) bool holdTermination(void function(int) @safe nothrow handler) nothrow @nogc
    {
        if (handler is null || exitHandler !is null)
            return false;
        exitHandler = handler;
        if (on_exit(&onExit, null) != 0)
        {
            exitHandler = null;
            return false;
        }
        cast(void) rt_init();
        return true;
    }

    /// Whether the caller is druntime's main thread.
    // SAFETY: thread_isMainThread compares the caller's druntime thread object with the main one.
    @trusted package(flint.conc) bool onMainThread() nothrow @nogc
    {
        import core.thread.threadbase : thread_isMainThread;

        return thread_isMainThread();
    }

    /// Wait for every non-daemon druntime thread, as `rt_term` does before module destructors. From the main thread
    /// only: another thread would join itself.
    // SAFETY: thread_joinAll joins only druntime-registered non-daemon threads; a failure is ignored, as exit goes on.
    @trusted package(flint.conc) void joinUserThreads() nothrow
    {
        import core.thread.threadbase : thread_joinAll;

        try
            thread_joinAll();
        catch (Exception)
        {
        }
    }

    /// Flush every C stream, as `exit` would, before a possible `_exit`.
    // SAFETY: fflush(null) flushes the C library's own streams.
    @trusted package(flint.conc) void flushStreams() nothrow @nogc
    {
        import core.stdc.stdio : fflush;

        fflush(null);
    }

    /// Finish druntime's termination that `holdTermination` held: `rt_term` (module destructors, the final
    /// collection, thread_term). For the main thread's exit after `main` returned.
    // SAFETY: called once, from the exit handler on the main thread, after every user thread was joined and no
    // daemon thread runs; it drops the count holdTermination added.
    @trusted package(flint.conc) void finishTermination() nothrow
    {
        try
            cast(void) rt_term();
        catch (Exception)
        {
        }
    }

    /// Leave the process with `status` now, without druntime's termination or the C library's handlers.
    // SAFETY: _exit takes an integer and never returns.
    @trusted package(flint.conc) noreturn leaveNow(int status) nothrow @nogc
    {
        import core.sys.posix.unistd : _exit;

        _exit(status);
    }

    private __gshared void function(int) @safe nothrow exitHandler;

    // SAFETY: glibc calls this once, during exit, with the status; it only forwards it.
    @trusted private extern (C) void onExit(int status, void*) nothrow
    {
        if (exitHandler !is null)
            exitHandler(status);
    }

    private extern (C) int on_exit(void function(int, void*) nothrow, void*) @system nothrow @nogc;
    private extern (C) int rt_init() nothrow @nogc;
    private extern (C) int rt_term();
}
