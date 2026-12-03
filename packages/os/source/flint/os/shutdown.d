/++
The process's exit hooks: Java's `Runtime.addShutdownHook` registry and the order in which a normal exit runs it.
The hooks run once, on a normal exit: when `main` returns (`flint.conc.threadexit`'s exit handler on glibc, this
module's destructor elsewhere, after every non-daemon thread has ended) or through `exitAfterHooks` (Java's
`Runtime.exit`). Every hook's `start` runs first, then every hook's `finish`, so Java's hook threads all start before
any is joined. Then the daemon threads are settled (`flint.conc.threadexit`) and the process ends without waiting for
them.

Registration closes when the hooks begin: `addExitHook` and `removeExitHook` answer `closed` from then on. A second
caller of `runExitHooks` while the hooks run parks for good, as Java's `exit` blocks during shutdown; `halt`
(`flint.os.runtime.haltProcess`) still ends the process at once. `halt` and a signal that kills the process run no
hooks.
+/
module flint.os.shutdown;

import core.atomic : atomicLoad, atomicStore, cas;
import flint.conc.slot : ProcessSlot;

@safe:

/// One exit hook. Both delegates must handle their own failures.
struct ExitHook
{
    /// Runs first, for every hook in registration order.
    void delegate() @safe nothrow start;
    /// Runs once every hook started, for every hook in registration order; may be null.
    void delegate() @safe nothrow finish;
}

/// What `addExitHook` and `removeExitHook` did.
enum HookChange
{
    /// Added or removed.
    done,
    /// `addExitHook`: the key is registered already.
    duplicate,
    /// `removeExitHook`: the key is not registered.
    absent,
    /// The hooks have begun to run; the registry no longer changes.
    closed,
}

/// Register `hook` under `key`, an object identity (Java's `IdentityHashMap` key). Allocates its entry.
HookChange addExitHook(Object key, ExitHook hook) nothrow
{
    assert(key !is null && hook.start !is null);
    auto table = registry();
    table.lock();
    scope (exit)
        table.unlock();
    if (atomicLoad(phase) != Phase.open)
        return HookChange.closed;
    foreach (existing; table.keys)
        if (existing is key)
            return HookChange.duplicate;
    table.keys ~= key;
    table.hooks ~= hook;
    return HookChange.done;
}

/// Unregister the hook under `key`.
HookChange removeExitHook(Object key) nothrow @nogc
{
    auto table = table_.get();
    if (table is null)
        return exitHooksClosed() ? HookChange.closed : HookChange.absent;
    table.lock();
    scope (exit)
        table.unlock();
    if (atomicLoad(phase) != Phase.open)
        return HookChange.closed;
    foreach (index, existing; table.keys)
        if (existing is key)
        {
            foreach (later; index + 1 .. table.keys.length)
            {
                table.keys[later - 1] = table.keys[later];
                table.hooks[later - 1] = table.hooks[later];
            }
            table.keys[$ - 1] = null;
            table.hooks[$ - 1] = ExitHook.init;
            table.keys = table.keys[0 .. $ - 1];
            table.hooks = table.hooks[0 .. $ - 1];
            return HookChange.done;
        }
    return HookChange.absent;
}

/// Whether the hooks have begun to run, so the registry is closed.
bool exitHooksClosed() nothrow @nogc
{
    return atomicLoad(phase) != Phase.open;
}

/// Run the hooks, once: every `start`, then every `finish`. Returns at once when they have run; parks for good when
/// another thread is running them (it ends the process).
void runExitHooks() nothrow
{
    import flint.conc.threadexit : parkUntilExit;

    if (!cas(&phase, cast(uint) Phase.open, cast(uint) Phase.running))
    {
        if (atomicLoad(phase) == Phase.running)
            parkUntilExit();
        return;
    }
    auto table = registry();
    ExitHook[] hooks;
    {
        table.lock();
        scope (exit)
            table.unlock();
        hooks = table.hooks;
        table.keys = null;
        table.hooks = null;
    }
    foreach (hook; hooks)
        hook.start();
    foreach (hook; hooks)
        if (hook.finish !is null)
            hook.finish();
    atomicStore(phase, cast(uint) Phase.done);
}

/// Java's `Runtime.exit`: run the hooks, then leave the process with `status` through C `exit`, whose handler
/// (`flint.conc.threadexit`) flushes the C streams and ends the process at once (`_exit` with `status`) when a daemon
/// thread is still running.
noreturn exitAfterHooks(int status) nothrow
{
    import flint.conc.threadexit : markExplicitExit, settleThreads;
    import flint.os.runtime : exitProcess;

    markExplicitExit();
    runExitHooks();
    version (CRuntime_Glibc)
    {
    }
    else
        cast(void) settleThreads();
    exitProcess(status);
}

// The exit handler in flint.conc.threadexit runs the hooks when main returns; this module's destructor runs them where
// that handler is missing.
shared static this() nothrow @nogc
{
    import flint.conc.threadexit : installExitRunner;

    installExitRunner(&runExitHooks);
}

shared static ~this() nothrow
{
    runExitHooks();
}

private enum Phase : uint
{
    open,
    running,
    done,
}

private shared uint phase;
private shared ProcessSlot!HookTable table_;

// The registered keys and hooks, side by side, under a spin guard: every section is short and never waits.
private final class HookTable
{
    Object[] keys;
    ExitHook[] hooks;
    private shared uint guard;

    void lock() nothrow @nogc
    {
        while (!cas(&guard, 0u, 1u))
        {
        }
    }

    void unlock() nothrow @nogc
    {
        atomicStore(guard, 0u);
    }
}

private HookTable registry() nothrow
{
    auto table = table_.get();
    return table !is null ? table : table_.setIfAbsent(new HookTable);
}
