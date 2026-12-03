module flint.os.shutdown_test;

import flint.os.shutdown : addExitHook, ExitHook, exitHooksClosed, HookChange, removeExitHook, runExitHooks;

@safe:

private final class Recorder
{
    string events;

    ExitHook hook(char name) nothrow
    {
        auto mark = new Mark(this, name);
        return ExitHook(&mark.start, &mark.finish);
    }
}

private final class Mark
{
    Recorder recorder;
    char name;

    this(Recorder recorder, char name) nothrow
    {
        this.recorder = recorder;
        this.name = name;
    }

    void start() nothrow
    {
        recorder.events ~= name;
    }

    void finish() nothrow
    {
        recorder.events ~= cast(char)(name - 32);
    }
}

@("exit hooks: add, a duplicate key, remove and an absent key, while the registry is open")
unittest
{
    auto recorder = new Recorder;
    auto first = new Object;
    auto second = new Object;
    assert(!exitHooksClosed());
    assert(removeExitHook(first) == HookChange.absent);
    assert(addExitHook(first, recorder.hook('a')) == HookChange.done);
    assert(addExitHook(first, recorder.hook('b')) == HookChange.duplicate);
    assert(addExitHook(second, recorder.hook('b')) == HookChange.done);
    assert(removeExitHook(first) == HookChange.done);
    assert(removeExitHook(first) == HookChange.absent);
    assert(removeExitHook(second) == HookChange.done);
    assert(recorder.events.length == 0);
}

version (Posix)
{
    // SAFETY: test helper; the child disables collections (the parent's other threads do not exist in it), runs the
    // hooks and reports through its exit status; the parent waits on its own child.
    @trusted private int hooksInChild()
    {
        import core.memory : GC;
        import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
        import core.sys.posix.unistd : _exit, fork;

        const child = fork();
        if (child == 0)
        {
            GC.disable();
            auto recorder = new Recorder;
            auto keys = [new Object, new Object, new Object];
            int failures;
            foreach (index, key; keys)
                if (addExitHook(key, recorder.hook(cast(char)('a' + index))) != HookChange.done)
                    failures |= 1;
            if (removeExitHook(keys[1]) != HookChange.done)
                failures |= 2;
            runExitHooks();
            if (recorder.events != "acAC")
                failures |= 4;
            if (!exitHooksClosed() || removeExitHook(keys[0]) != HookChange.closed)
                failures |= 8;
            if (addExitHook(new Object, recorder.hook('z')) != HookChange.closed)
                failures |= 8;
            runExitHooks();
            if (recorder.events != "acAC")
                failures |= 16;
            _exit(failures);
        }
        int raw;
        waitpid(child, &raw, 0);
        return WIFEXITED(raw) ? WEXITSTATUS(raw) : -1;
    }

    @("exit hooks: every start, then every finish, once; the registry closes")
    unittest
    {
        assert(hooksInChild() == 0);
    }

    private final class PipeHook
    {
        int fd;

        this(int fd) nothrow
        {
            this.fd = fd;
        }

        // SAFETY: test helper; writes one byte from a literal to the child's own pipe.
        void start() @trusted nothrow
        {
            import core.sys.posix.unistd : write;

            write(fd, "s".ptr, 1);
        }

        // SAFETY: test helper; writes one byte from a literal to the child's own pipe.
        void finish() @trusted nothrow
        {
            import core.sys.posix.unistd : write;

            write(fd, "f".ptr, 1);
        }
    }

    // SAFETY: test helper; the child writes one byte per hook phase to a pipe and leaves through exitAfterHooks.
    @trusted private int exitInChild(out char[4] seen, out size_t length)
    {
        import core.memory : GC;
        import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
        import core.sys.posix.unistd : _exit, close, fork, pipe, read;
        import flint.os.shutdown : exitAfterHooks;

        int[2] ends;
        if (pipe(ends) != 0)
            return -2;
        const child = fork();
        if (child == 0)
        {
            GC.disable();
            close(ends[0]);
            const fd = ends[1];
            auto pipeHook = new PipeHook(fd);
            addExitHook(new Object, ExitHook(&pipeHook.start, &pipeHook.finish));
            exitAfterHooks(7);
        }
        close(ends[1]);
        length = 0;
        for (;;)
        {
            const got = read(ends[0], seen.ptr + length, seen.length - length);
            if (got <= 0)
                break;
            length += got;
        }
        close(ends[0]);
        int raw;
        waitpid(child, &raw, 0);
        return WIFEXITED(raw) ? WEXITSTATUS(raw) : -1;
    }

    @("exitAfterHooks runs the hooks, then leaves with the status given")
    unittest
    {
        char[4] seen;
        size_t length;
        assert(exitInChild(seen, length) == 7);
        assert(seen[0 .. length] == "sf");
    }
}

version (CRuntime_Glibc)
{
    // Exit scenarios in a child (this test binary with FLINT_SHUTDOWN_SCENARIO set): a hook that writes "hook", a
    // daemon thread that never stops running, then main's return (status 1: the tester reports a failure) or an
    // explicit exit with status 9.
    private __gshared const(char)* scenario;
    private shared uint spins;

    shared static this() @system
    {
        import core.runtime : Runtime;
        import core.stdc.stdlib : getenv;

        scenario = getenv("FLINT_SHUTDOWN_SCENARIO");
        if (scenario !is null)
            Runtime.extendedModuleUnitTester = &runScenario;
    }

    private final class PrintHook
    {
        void start() @trusted nothrow
        {
            import core.stdc.stdio : printf;

            printf("hook\n");
        }
    }

    private void spin() @safe nothrow
    {
        import core.atomic : atomicOp;

        for (;;)
            atomicOp!"+="(spins, 1u);
    }

    private imported!"core.runtime".UnitTestResult runScenario() @system
    {
        import core.atomic : atomicLoad;
        import core.runtime : UnitTestResult;
        import core.stdc.string : strcmp;
        import flint.conc.threadexit : startDaemonThread;
        import flint.os.shutdown : exitAfterHooks;

        auto hook = new PrintHook;
        addExitHook(hook, ExitHook(&hook.start, null));
        cast(void) startDaemonThread(() @safe nothrow => spin());
        while (atomicLoad(spins) == 0)
        {
        }
        if (strcmp(scenario, "explicit") == 0)
            exitAfterHooks(9);
        return UnitTestResult(1, 0, false, false);
    }

    private int runChild(string name, out string output) @system
    {
        import std.file : thisExePath;
        import std.process : execute;

        auto child = execute([thisExePath], ["FLINT_SHUTDOWN_SCENARIO": name]);
        output = child.output;
        return child.status;
    }

    @("exit hooks run, then a busy daemon thread makes the process leave with main's status or exit's")
    @system unittest
    {
        foreach (_; 0 .. 20)
        {
            string output;
            assert(runChild("return", output) == 1 && output == "hook\n", output);
            assert(runChild("explicit", output) == 9 && output == "hook\n", output);
        }
    }
}
