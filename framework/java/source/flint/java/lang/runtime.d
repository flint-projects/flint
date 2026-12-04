/*
 * Copyright (c) 1995, 2022, Oracle and/or its affiliates. All rights reserved.
 * Copyright (c) 2019, Azul Systems, Inc. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/Runtime.java
// Modified by the Flint authors: the natives call flint.os.runtime and druntime's collector; the shutdown hooks are
// flint.os.shutdown's registry (ApplicationShutdownHooks); no exec, version, SecurityManager or JNI loading.
module flint.java.lang.runtime;

@safe:

/++
Java's `Runtime`: the running process's processors, memory and exit. The natives map onto `flint.os.runtime`
(`availableProcessors`, exit and halt) and druntime's collector (`GC.stats`, `GC.collect`).

Adapted: `getRuntime` returns a new, stateless object on each call (no module-level mutable state); every
`Runtime` answers alike. `maxMemory` is `long.max`, as Java reports for an unlimited heap, since D's collector has no
heap limit. The shutdown hooks live in `flint.os.shutdown`'s process-wide registry: they run once, when `main`
returns (after every non-daemon thread has ended) or on `exit`, each hook thread started before any is joined, as
Java's `ApplicationShutdownHooks` does. `exit` then leaves through C `exit` (its `atexit` handlers run) without waiting
for daemon threads; `halt` runs no hooks. A hook whose `start` fails (it was started meanwhile) is skipped, where Java
abandons the hooks not yet started. `exec` takes a command array (`ProcessBuilder`); `exec(String)` (its
`StringTokenizer` split), `version` (`Runtime.Version`), `load` and `loadLibrary` (JNI, excluded) are not declared.
+/
// port:generated port-skeleton/1 openjdk@21.0.13 java.lang.Runtime sha256:ad94b545e62cd072a389a96f89fe351eb6f8a5f6971950fc8099251c4c26fef0
/// Every Java application has a single instance of class `Runtime` that allows the application to interface with the
/// environment in which the application is running. The current runtime can be obtained from the `getRuntime` method.
/// An application cannot create its own instance of this class. <h2><a id="shutdown">Shutdown Sequence</a></h2> The
/// Java Virtual Machine initiates the shutdown sequence in response to one of several events: when the number of `live`
/// non-daemon threads drops to zero for the first time (see note below on the JNI Invocation API); when the
/// `Runtime.exit` or `System.exit` method is called for the first time; or when some external event occurs, such as an
/// interrupt or a signal is received from the operating system. At the beginning of the shutdown sequence, the
/// registered shutdown hooks are `started` in some unspecified order. They run concurrently with any daemon or
/// non-daemon threads that were `alive` at the beginning of the shutdown sequence. After the shutdown sequence has
/// begun, registration and de-registration of shutdown hooks with `addShutdownHook` and `removeShutdownHook` is
/// prohibited. However, creating and starting new threads is permitted. New threads run concurrently with the
/// registered shutdown hooks and with any daemon or non-daemon threads that are already running. The shutdown sequence
/// finishes when all shutdown hooks have terminated. At this point, the Java Virtual Machine terminates as described
/// below. It is possible that one or more shutdown hooks do not terminate, for example, because of an infinite loop. In
/// this case, the shutdown sequence will never finish. Other threads and shutdown hooks continue to run and can
/// terminate the JVM via the `halt` method. Prior to the beginning of the shutdown sequence, it is possible for a
/// program to start a shutdown hook by calling its `start` method explicitly. If this occurs, the behavior of the
/// shutdown sequence is unspecified. <h2><a id="termination">Java Virtual Machine Termination</a></h2> The JVM
/// terminates when the shutdown sequence finishes or when `halt` is called. In contrast to `exit`, the `halt` method
/// does not initiate the shutdown sequence. When the JVM terminates, all threads are immediately prevented from
/// executing any further Java code. This includes shutdown hooks as well as daemon and non-daemon threads. This means,
/// for example, that: threads' current methods do not complete normally or abruptly; `finally` clauses are not
/// executed; `uncaught exception handlers` are not run; and resources opened with try-with-resources are not `closed`;
final class Runtime
{
    // port:hand java.lang.Runtime
    private this() pure nothrow @nogc
    {
    }

    /// The runtime of the current process.
    static Runtime getRuntime() pure nothrow
    {
        return new Runtime;
    }

    /++
    End the process with `status`; nonzero means abnormal termination. Runs the shutdown hooks first, once; a call
    while they run (from a hook or another thread) blocks for good, as Java's does. Never returns.
    +/
    void exit()(int status) nothrow
    {
        import flint.os.shutdown : exitAfterHooks;

        exitAfterHooks(status);
    }

    /++
    Run `hook`, an unstarted thread, when the process exits normally: `main` returns once every non-daemon thread
    has ended, or `exit` is called. Throws `NullPointerException` for a null hook, `IllegalArgumentException` "Hook
    already running" for a thread that is alive and "Hook previously registered" for one registered already, and
    `IllegalStateException` "Shutdown in progress" once the hooks have begun.
    +/
    void addShutdownHook()(imported!"flint.java.lang.thread".Thread hook)
    {
        import flint.os.shutdown : addExitHook, ExitHook, exitHooksClosed, HookChange;

        if (exitHooksClosed())
            throwShutdownInProgress();
        if (hook is null)
            throwHookNull();
        if (hook.isAlive())
            throwHookArgument("Hook already running");
        auto run = new ShutdownHookRun!()(hook);
        final switch (addExitHook(hook, ExitHook(&run.start, &run.finish)))
        {
        case HookChange.done:
        case HookChange.absent:
            return;
        case HookChange.duplicate:
            throwHookArgument("Hook previously registered");
        case HookChange.closed:
            throwShutdownInProgress();
        }
    }

    /++
    Unregister `hook`; whether it was registered. Throws `IllegalStateException` "Shutdown in progress" once the hooks
    have begun, and `NullPointerException` for a null hook.
    +/
    bool removeShutdownHook()(imported!"flint.java.lang.thread".Thread hook)
    {
        import flint.os.shutdown : exitHooksClosed, HookChange, removeExitHook;

        if (exitHooksClosed())
            throwShutdownInProgress();
        if (hook is null)
            throwHookNull();
        const change = removeExitHook(hook);
        if (change == HookChange.closed)
            throwShutdownInProgress();
        return change == HookChange.done;
    }

    /// End the process with `status` at once, without exit handlers. Never returns.
    void halt(int status) nothrow @nogc
    {
        import flint.os.runtime : haltProcess;

        haltProcess(status);
    }

    /// Start `cmdarray` in a new process: `new ProcessBuilder(cmdarray).start()`.
    imported!"flint.java.lang.process".Process exec()(string[] cmdarray)
    {
        return exec(cmdarray, null, null);
    }

    /// Start `cmdarray` with `envp` (`NAME=value` entries; null to inherit) as its whole environment.
    imported!"flint.java.lang.process".Process exec()(string[] cmdarray, string[] envp)
    {
        return exec(cmdarray, envp, null);
    }

    /// Start `cmdarray` with `envp` (null to inherit) in `dir` (null for this process's working directory).
    imported!"flint.java.lang.process".Process exec()(string[] cmdarray, string[] envp,
            imported!"flint.java.io.file".File dir)
    {
        import flint.java.lang.processbuilder : ProcessBuilder;

        return new ProcessBuilder(cmdarray).environment(envp).directory(dir).start();
    }

    /// The number of processors this process may run on, at least 1.
    int availableProcessors() nothrow @nogc
    {
        import flint.os.runtime : processors = availableProcessors;

        return cast(int) processors();
    }

    /// The collector's free bytes within the memory it holds.
    long freeMemory() nothrow @nogc
    {
        import core.memory : GC;

        return cast(long) GC.stats().freeSize;
    }

    /// The memory the collector holds: used plus free bytes.
    long totalMemory() nothrow @nogc
    {
        import core.memory : GC;

        const stats = GC.stats();
        return cast(long)(stats.usedSize + stats.freeSize);
    }

    /// The most memory the collector will try to use: `long.max`, D's collector having no limit.
    long maxMemory() pure nothrow @nogc
    {
        return long.max;
    }

    /// Run a full collection, which finalizes and clears what is unreachable.
    void gc() nothrow
    {
        import core.memory : GC;

        GC.collect();
    }

    /// Run pending finalization: D's collector finalizes during each collection, so there is none left to run.
    void runFinalization() pure nothrow @nogc
    {
    }
    // port:end-hand

    // port:pending java.lang.Runtime#currentRuntime: a constant whose initializer is not a literal

    // port:pending java.lang.Runtime#load(String): method annotation @CallerSensitive

    // port:pending java.lang.Runtime#load0(Class,String): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.Runtime#loadLibrary(String): method annotation @CallerSensitive

    // port:pending java.lang.Runtime#loadLibrary0(Class,String): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.Runtime#version: mutable static state

    // port:pending java.lang.Runtime#version(): type java.lang.Runtime.Version is not mapped to a D symbol

    // port:pending java.lang.Runtime.Version: a nested class (R13): does not compile (dmd): Error: class `flint.java.lang.runtime.Runtime.Version` interface function `int compareTo(Version other) @safe` is not implemented

    // port:pending java.lang.Runtime.VersionPattern: a nested class (R13)
}
// port:end

// ApplicationShutdownHooks.runHooks for one hook: start its thread, then, once every hook started, join it, ignoring
// interrupts.
private final class ShutdownHookRun()
{
    import flint.java.lang.thread : Thread;

    private Thread hook_;

    this(Thread hook) pure nothrow @nogc
    {
        hook_ = hook;
    }

    void start() nothrow
    {
        try
            hook_.start();
        catch (Exception)
        {
        }
    }

    void finish() nothrow
    {
        import flint.java.lang.interruptedexception : InterruptedException;

        for (;;)
        {
            try
            {
                hook_.join();
                return;
            }
            catch (InterruptedException)
            {
            }
            catch (Exception)
            {
                return;
            }
        }
    }
}

private noreturn throwShutdownInProgress()()
{
    pragma(inline, false);
    import flint.java.lang.illegalstateexception : IllegalStateException;

    throw new IllegalStateException("Shutdown in progress");
}

private noreturn throwHookArgument()(string message)
{
    pragma(inline, false);
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException(message);
}

private noreturn throwHookNull()()
{
    pragma(inline, false);
    import flint.java.internal.nullcheck : throwNullPointerException;

    throwNullPointerException();
}
