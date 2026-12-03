// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Native daemon threads for `flint.java.lang.thread`'s `setDaemon`: `flint.conc.threadexit`'s daemon threads, which
/// never hold the process open nor overlap its exit, and the park brackets their waits run. A leaf of its own, so
/// only programs that make a daemon thread link `flint.conc.threadexit`.
module flint.java.nativedaemonthread;

import flint.conc.park : wakeAll;
import flint.java.nativethreadidentity : setSpawnedThreadIdentity;

@safe:

/// As `flint.java.nativethreadlifecycle.nativeThreadSpawn`, on a daemon thread. Returns once the thread runs.
package(flint.java) bool nativeDaemonThreadSpawn(Object owner, void delegate() @safe nothrow 
        body,
        void delegate() @safe nothrow onFinish, shared(uint)* joinWord) @safe
{
    import flint.conc.threadexit : startDaemonThread;

    if (body is null || onFinish is null || joinWord is null)
        return false;

    void delegate() @safe nothrow seeded = () {
        setSpawnedThreadIdentity(owner);
        scope (exit)
        {
            setSpawnedThreadIdentity(null);
            onFinish();
            wakeAll(*joinWord);
        }
        body();
    };

    const started = startDaemonThread(seeded);
    return started.code == typeof(started.code).ok;
}

/// What a daemon thread's waits run before each park (`InterruptWait.beforePark`): it stops counting as running.
package(flint.java) void daemonBeforePark() @safe nothrow @nogc
{
    import flint.conc.threadexit : beginDaemonWait;

    beginDaemonWait();
}

/// What a daemon thread's waits run after each park (`InterruptWait.afterPark`): once the process exits, it parks
/// for good.
package(flint.java) void daemonAfterPark() @safe nothrow @nogc
{
    import flint.conc.threadexit : endDaemonWait;

    endDaemonWait();
}
