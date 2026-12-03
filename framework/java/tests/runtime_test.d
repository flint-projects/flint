// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Runtime` against the process it runs in. Its answers depend on the machine and the moment, so a recorded golden
can't fix them; these original tests check them against druntime and the platform instead.
+/
module runtime_test;

import flint.java.lang.runtime : Runtime;

@safe:

@("Runtime reports this process's processors and the collector's memory")
unittest
{
    import core.memory : GC;
    import std.parallelism : totalCPUs;

    auto runtime = Runtime.getRuntime();
    assert(runtime.availableProcessors() >= 1);
    version (linux)
        assert(runtime.availableProcessors() == totalCPUs);
    auto keep = new ubyte[1 << 20];
    const total = runtime.totalMemory(), free = runtime.freeMemory();
    assert(total >= keep.length && free >= 0 && free <= total);
    assert(runtime.maxMemory() == long.max && runtime.maxMemory() >= total);
    const stats = GC.stats();
    assert(total == cast(long)(stats.usedSize + stats.freeSize));
    runtime.gc();
    runtime.runFinalization();
    assert(Runtime.getRuntime() !is runtime, "a new stateless object per call");
}

version (Posix) @("Runtime.exit and Runtime.halt end a child process with the status given")
unittest
{
    import std.file : thisExePath;
    import std.process : environment, execute;

    // The child is this test binary again: when it reaches this test with the variable set, it leaves at once.
    const mode = environment.get("FLINT_RUNTIME_TEST_EXIT");
    if (mode == "exit")
        Runtime.getRuntime().exit(3);
    if (mode == "halt")
        Runtime.getRuntime().halt(5);
    foreach (childMode, status; ["exit": 3, "halt": 5])
    {
        const child = execute([thisExePath()], ["FLINT_RUNTIME_TEST_EXIT": childMode]);
        assert(child.status == status, childMode);
    }
}
