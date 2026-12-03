/++
The processor count and process exit behind `flint.os.runtime`.
+/
module flint.os.sys.runtime;

@safe:

version (linux)
    import core.sys.linux.sched : CPU_ISSET, cpu_set_t, sched_getaffinity;
else version (Posix)
    import core.sys.posix.unistd : _SC_NPROCESSORS_ONLN, sysconf;
else version (Windows)
    import core.sys.windows.winbase : GetCurrentProcess, GetProcessAffinityMask;

/// The CPUs in this process's affinity mask (the online count where there is no mask), at least 1.
// SAFETY: each platform query writes only a local mask or returns a count; no pointer is retained.
package(flint.os) uint affinityProcessors() @trusted nothrow @nogc
{
    uint count;
    version (linux)
    {
        cpu_set_t mask;
        if (sched_getaffinity(0, mask.sizeof, &mask) == 0)
            foreach (cpu; 0 .. cpu_set_t.sizeof * 8)
                if (CPU_ISSET(cpu, &mask))
                    ++count;
    }
    else version (Posix)
    {
        const online = sysconf(_SC_NPROCESSORS_ONLN);
        count = online > 0 ? cast(uint) online : 0;
    }
    else version (Windows)
    {
        size_t processMask, systemMask;
        if (GetProcessAffinityMask(GetCurrentProcess(), &processMask, &systemMask))
            foreach (cpu; 0 .. size_t.sizeof * 8)
                if (processMask & (cast(size_t) 1 << cpu))
                    ++count;
    }
    return count == 0 ? 1 : count;
}

/// Leave the process with `status`: C `exit`, which runs `atexit` handlers and flushes C streams.
// SAFETY: exit takes an integer and never returns; no memory is passed.
package(flint.os) noreturn exitWith(int status) @trusted nothrow @nogc
{
    import core.stdc.stdlib : exit;

    exit(status);
}

/// Leave the process with `status` at once (`_exit`): no handlers, no flushing.
// SAFETY: _exit takes an integer and never returns; no memory is passed.
package(flint.os) noreturn haltWith(int status) @trusted nothrow @nogc
{
    version (Posix)
    {
        import core.sys.posix.unistd : _exit;

        _exit(status);
    }
    else
    {
        import core.stdc.stdlib : _Exit;

        _Exit(status);
    }
}

version (Posix) version (unittest)
{
    // SAFETY: test helper; the child only calls the exit function under test, the parent waits on its own child.
    @trusted private int childStatus(bool halt, int status)
    {
        import core.sys.posix.sys.wait : WEXITSTATUS, waitpid;
        import core.sys.posix.unistd : fork;

        const child = fork();
        if (child == 0)
        {
            if (halt)
                haltWith(status);
            exitWith(status);
        }
        int raw;
        waitpid(child, &raw, 0);
        return WEXITSTATUS(raw);
    }

    @("exit and halt leave a child process with the status given")
    unittest
    {
        assert(childStatus(false, 7) == 7);
        assert(childStatus(true, 42) == 42);
    }
}
