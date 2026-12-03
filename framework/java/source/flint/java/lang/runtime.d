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
// Modified by the Flint authors: the natives call flint.os.runtime and druntime's collector; no shutdown hooks, exec,
// version, SecurityManager or JNI loading.
module flint.java.lang.runtime;

@safe:

/++
Java's `Runtime`: the running process's processors, memory and exit. The natives map onto `flint.os.runtime`
(`availableProcessors`, exit and halt) and druntime's collector (`GC.stats`, `GC.collect`).

Adapted: `getRuntime` returns a new, stateless object on each call (no module-level mutable state); every
`Runtime` answers alike. `maxMemory` is `long.max`, as Java reports for an unlimited heap, since D's collector has no
heap limit. `exit` leaves through C `exit` (its `atexit` handlers run); shutdown hooks are not ported yet, so there
are none to run. `exec` (no `Process` yet), `version` (`Runtime.Version`), the shutdown hooks, `load` and
`loadLibrary` (JNI, excluded) are not declared.
+/
// port:generated port-skeleton/1 openjdk@21.0.13 java.lang.Runtime sha256:e691fc63226950761633771f5fdab5963c43b56d1cdeaafb387eac416b9a18da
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

    /// End the process with `status`; nonzero means abnormal termination. Never returns.
    void exit(int status) nothrow @nogc
    {
        import flint.os.runtime : exitProcess;

        exitProcess(status);
    }

    /// End the process with `status` at once, without exit handlers. Never returns.
    void halt(int status) nothrow @nogc
    {
        import flint.os.runtime : haltProcess;

        haltProcess(status);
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

    // port:pending java.lang.Runtime#addShutdownHook(Thread): the body is not written yet (--strip-pending)

    // port:pending java.lang.Runtime#currentRuntime: a constant whose initializer is not a literal

    // port:pending java.lang.Runtime#exec(String): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#exec(String,String[]): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#exec(String,String[],File): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#exec(String[]): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#exec(String[],String[]): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#exec(String[],String[],File): type java.lang.Process is not mapped to a D symbol

    // port:pending java.lang.Runtime#load(String): method annotation @CallerSensitive

    // port:pending java.lang.Runtime#load0(Class,String): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.Runtime#loadLibrary(String): method annotation @CallerSensitive

    // port:pending java.lang.Runtime#loadLibrary0(Class,String): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.Runtime#removeShutdownHook(Thread): the body is not written yet (--strip-pending)

    // port:pending java.lang.Runtime#version: mutable static state

    // port:pending java.lang.Runtime#version(): type java.lang.Runtime.Version is not mapped to a D symbol

    // port:pending java.lang.Runtime.Version: a nested class (R13): does not compile (dmd): Error: class `flint.java.lang.runtime.Runtime.Version` interface function `int compareTo(Version other) @safe` is not implemented

    // port:pending java.lang.Runtime.VersionPattern: a nested class (R13)
}
// port:end
