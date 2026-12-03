module flint.conc.threadexit_test;

import core.atomic : atomicLoad, atomicOp;
import core.thread : Thread;
import flint.arena : Status;
import flint.conc.park : park, wakeAll;
import flint.conc.threadexit : enterTransition, leaveTransition, processExiting, settleThreads, startDaemonThread;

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
    foreach (_; 0 .. 1000)
    {
        if (enterTransition())
        {
            leaveTransition();
            break;
        }
    }
    assert(!processExiting());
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
