module flint.conc.threadexit_test;

import core.atomic : atomicLoad, atomicOp;
import core.thread : Thread;
import flint.arena : Status;
import flint.conc.park : park, wakeAll;
import flint.conc.threadexit : daemonThreadsIdle, enterTransition, leaveTransition, processExiting,
    settleThreads, startDaemonThread;

@safe:

private final class Tally
{
    shared uint finished;
    shared uint daemons;

    void record() nothrow
    {
        bool daemon;
        try
            daemon = Thread.getThis() !is null && Thread.getThis().isDaemon;
        catch (Exception)
        {
        }
        if (daemon)
            atomicOp!"+="(daemons, 1u);
        atomicOp!"+="(finished, 1u);
        wakeAll(finished);
    }

    void nothing() nothrow
    {
    }
}

@("startDaemonThread: 64 daemon threads run, register with druntime as daemons and unregister as they end")
unittest
{
    enum count = 64;
    auto tally = new Tally;
    foreach (_; 0 .. count)
        assert(startDaemonThread(&tally.record).code == Status.ok);
    for (uint seen = atomicLoad(tally.finished); seen < count; seen = atomicLoad(tally.finished))
        park(tally.finished, seen, 1_000_000_000);
    assert(atomicLoad(tally.daemons) == count);
    // Every thread leaves its teardown transition; none stays counted.
    foreach (_; 0 .. 2000)
    {
        if (daemonThreadsIdle())
            break;
        park(tally.finished, count, 1_000_000);
    }
    assert(daemonThreadsIdle() && !processExiting());
}

@("startDaemonThread: a null entry is refused")
unittest
{
    assert(startDaemonThread(null).code == Status.invalidArgument);
}

version (Posix)
{
    // SAFETY: test helper; the child uses only atomics, the futex and _exit, and the parent waits on its own child.
    @trusted private int settleInChild()
    {
        import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
        import core.sys.posix.unistd : _exit, fork;

        const child = fork();
        if (child == 0)
        {
            int failures;
            if (processExiting())
                failures |= 1;
            if (!enterTransition())
                failures |= 2;
            leaveTransition();
            if (!settleThreads(50_000_000))
                failures |= 4;
            if (!processExiting() || enterTransition())
                failures |= 8;
            if (startDaemonThread(&(new Tally).nothing).code != Status.unavailable)
                failures |= 16;
            if (!settleThreads(0))
                failures |= 32;
            _exit(failures);
        }
        int raw;
        waitpid(child, &raw, 0);
        return WIFEXITED(raw) ? WEXITSTATUS(raw) : -1;
    }

    @("settleThreads: the process is exiting afterwards; no transition or daemon thread starts")
    unittest
    {
        assert(settleInChild() == 0);
    }

    // SAFETY: test helper; the child holds one transition open and checks that settling waits out its timeout.
    @trusted private int settleTimesOutInChild()
    {
        import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
        import core.sys.posix.unistd : _exit, fork;

        const child = fork();
        if (child == 0)
        {
            if (!enterTransition())
                _exit(1);
            _exit(settleThreads(20_000_000) ? 2 : 0);
        }
        int raw;
        waitpid(child, &raw, 0);
        return WIFEXITED(raw) ? WEXITSTATUS(raw) : -1;
    }

    @("settleThreads: a transition in flight holds the settle until its timeout")
    unittest
    {
        assert(settleTimesOutInChild() == 0);
    }
}

version (CRuntime_Glibc)
{
    // The exit scenarios run in a child: this test binary again, with FLINT_THREADEXIT_SCENARIO set. Its unit tester
    // starts the scenario's daemon thread, writes to stdout (a pipe, so the text stays in the C buffer until the exit
    // flushes it) and reports a failure without running any test, so main returns 1.
    private __gshared const(char)* scenario;
    private shared uint spins;
    private shared uint never;

    shared static this() @system
    {
        import core.runtime : Runtime;
        import core.stdc.stdlib : getenv;

        scenario = getenv("FLINT_THREADEXIT_SCENARIO");
        if (scenario !is null)
            Runtime.extendedModuleUnitTester = &runScenario;
    }

    shared static ~this() @system
    {
        import core.stdc.stdio : printf;

        if (scenario !is null)
            printf("module destructor\n");
    }

    private void spin() @safe nothrow
    {
        for (;;)
            atomicOp!"+="(spins, 1u);
    }

    private void idle() @safe nothrow
    {
        import flint.conc.threadexit : beginDaemonWait, endDaemonWait;

        for (;;)
        {
            beginDaemonWait();
            park(never, 0, long.max);
            endDaemonWait();
        }
    }

    private imported!"core.runtime".UnitTestResult runScenario() @system
    {
        import core.runtime : UnitTestResult;
        import core.stdc.stdio : printf;
        import core.stdc.string : strcmp;

        const busy = strcmp(scenario, "busy") == 0;
        foreach (_; 0 .. 3)
            cast(void) startDaemonThread(busy ? (() @safe nothrow => spin()) : (() @safe nothrow => idle()));
        while (busy && atomicLoad(spins) == 0)
        {
        }
        printf("before exit\n");
        return UnitTestResult(1, 0, false, false);
    }

    private struct Child
    {
        int status;
        string output;
        long millis;
    }

    // Run this binary with `name` as its scenario: its exit status, its stdout, and how long it took in milliseconds.
    private Child runChild(string name) @system
    {
        import core.time : MonoTime;
        import std.file : thisExePath;
        import std.process : execute;

        const started = MonoTime.currTime;
        auto child = execute([thisExePath], ["FLINT_THREADEXIT_SCENARIO": name]);
        return Child(child.status, child.output, (MonoTime.currTime - started).total!"msecs");
    }

    @("exit: a busy daemon thread makes the process leave at once with main's status, after flushing stdout")
    @system unittest
    {
        foreach (_; 0 .. 20)
        {
            const child = runChild("busy");
            assert(child.status == 1, "status");
            assert(child.output == "before exit\n", child.output);
            assert(child.millis < 2000);
        }
    }

    @("exit: daemon threads parked in Flint waits let druntime terminate normally, module destructors included")
    @system unittest
    {
        foreach (_; 0 .. 20)
        {
            const child = runChild("idle");
            assert(child.status == 1, "status");
            assert(child.output == "before exit\nmodule destructor\n", child.output);
        }
    }
}
