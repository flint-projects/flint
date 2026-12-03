/++
The process facts and exits `flint:java`'s `Runtime` maps onto: the processors this process may use (HotSpot's
`os::active_processor_count` without a container quota), and leaving the process with or without exit handlers.
+/
module flint.os.runtime;

@safe:

/// The number of CPUs in this process's affinity mask, at least 1. A container CPU quota is not applied.
uint availableProcessors() nothrow @nogc
{
    import flint.os.sys.runtime : affinityProcessors;

    return affinityProcessors();
}

/// Leave the process with `status`, running C `atexit` handlers and flushing C streams (Java's `Runtime.exit` once its
/// shutdown hooks ran).
noreturn exitProcess(int status) nothrow @nogc
{
    import flint.os.sys.runtime : exitWith;

    exitWith(status);
}

/// Leave the process with `status` at once, without handlers or flushing (Java's `Runtime.halt`).
noreturn haltProcess(int status) nothrow @nogc
{
    import flint.os.sys.runtime : haltWith;

    haltWith(status);
}

@("the processor count is the affinity mask's, at least one")
unittest
{
    import std.parallelism : totalCPUs;

    const count = availableProcessors();
    assert(count >= 1 && count <= 4096);
    version (linux)
        assert(count == totalCPUs, "std.parallelism also counts the affinity mask on Linux");
}
