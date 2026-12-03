// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Runtime.addShutdownHook` and `removeShutdownHook`, `Thread`'s daemon flag and `Cleaner`'s argument checks, replaying
the steps golden/GoldenShutdownHooks.java recorded on Temurin 21.0.13 in golden/runtime_hooks.tsv. Two deliberate
differences: a null hook's `NullPointerException` carries no helpful message (rulebook B22), and Java's
`IllegalThreadStateException` is the Thread facade's `IllegalStateException`. That the hooks run at exit is checked in
a child process.
+/
module runtime_hooks_test;

import flint.java.lang.ref_ : Cleaner;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.runtime : Runtime;
import flint.java.lang.thread : Thread;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private string outcome(T)(scope T delegate() @safe f)
{
    try
    {
        static if (is(T == bool))
            return f() ? "true" : "false";
        else static if (is(T == int))
            return f().to!string;
        else
            return f();
    }
    catch (Exception e)
    {
        string label = typeid(e).name;
        foreach_reverse (i, c; label)
            if (c == '.')
            {
                label = label[i + 1 .. $];
                break;
            }
        return "!" ~ label ~ ": " ~ (e.msg is null ? "null" : e.msg);
    }
}

private final class Nothing : Runnable
{
    void run()
    {
    }
}

private final class Gate : Runnable
{
    shared bool open;

    void run()
    {
        import core.atomic : atomicLoad;

        while (!atomicLoad(open))
            Thread.sleep(1);
    }
}

private final class Counter : Runnable
{
    int runs;

    void run()
    {
        ++runs;
    }
}

private struct Rows
{
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        lines ~= step ~ "\t" ~ outcome(f);
    }
}

private void registryRows(ref Rows r)
{
    auto rt = Runtime.getRuntime();
    auto hook = new Thread(new Nothing);
    auto other = new Thread(new Nothing);
    r.row("add null", () { rt.addShutdownHook(null); return "ok"; });
    r.row("remove null", () => rt.removeShutdownHook(null));
    r.row("remove unregistered", () => rt.removeShutdownHook(hook));
    r.row("add", () { rt.addShutdownHook(hook); return "ok"; });
    r.row("add again", () { rt.addShutdownHook(hook); return "ok"; });
    r.row("add other", () { rt.addShutdownHook(other); return "ok"; });
    r.row("remove", () => rt.removeShutdownHook(hook));
    r.row("remove again", () => rt.removeShutdownHook(hook));
    r.row("add after remove", () { rt.addShutdownHook(hook); return "ok"; });
    r.row("remove after re-add", () => rt.removeShutdownHook(hook));
    r.row("remove other", () => rt.removeShutdownHook(other));
}

private void liveHookRows(ref Rows r)
{
    import core.atomic : atomicStore;

    auto rt = Runtime.getRuntime();
    auto gate = new Gate;
    auto running = new Thread(gate);
    running.start();
    r.row("add running", () { rt.addShutdownHook(running); return "ok"; });
    atomicStore(gate.open, true);
    running.join();
    r.row("add terminated", () { rt.addShutdownHook(running); return "ok"; });
    r.row("remove terminated", () => rt.removeShutdownHook(running));
    r.row("add current", () { rt.addShutdownHook(Thread.currentThread()); return "ok"; });
}

private void daemonRows(ref Rows r)
{
    r.row("main isDaemon", () => Thread.currentThread().isDaemon());
    auto t = new Thread(new Nothing);
    r.row("new isDaemon", () => t.isDaemon());
    r.row("setDaemon true", () { t.setDaemon(true); return t.isDaemon(); });
    r.row("setDaemon false", () { t.setDaemon(false); return t.isDaemon(); });
}

private void cleanerRows(ref Rows r)
{
    auto cleaner = Cleaner.create();
    r.row("register null obj", () { cleaner.register(null, new Nothing); return "ok"; });
    r.row("register null action", () { cleaner.register(new Object, null); return "ok"; });
    r.row("register both null", () { cleaner.register(null, null); return "ok"; });
    auto counter = new Counter;
    auto held = new Object;
    auto cleanable = cleaner.register(held, counter);
    r.row("clean", () { cleanable.clean(); return counter.runs; });
    r.row("clean again", () { cleanable.clean(); return counter.runs; });
}

@("Runtime's shutdown-hook checks, Thread's daemon flag and Cleaner's checks match Temurin 21.0.13 step by step")
unittest
{
    Rows r;
    registryRows(r);
    liveHookRows(r);
    daemonRows(r);
    cleanerRows(r);
    string[] expected;
    foreach (line; lineSplitter(import("runtime_hooks.tsv")))
        expected ~= line;
    // A null hook's NullPointerException has no helpful message here (rulebook B22).
    expected[0] = "add null\t!NullPointerException: null";
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

version (Posix)
{
    private final class Report : Runnable
    {
        int fd;
        char mark;

        this(int fd, char mark)
        {
            this.fd = fd;
            this.mark = mark;
        }

        void run() @trusted
        {
            import core.sys.posix.unistd : write;

            Thread.sleep(5);
            char[2] bytes = [mark, Thread.currentThread().isDaemon() ? 'd' : 'u'];
            write(fd, bytes.ptr, bytes.length);
        }
    }

    // SAFETY: test helper; the child disables collections (the parent's other threads do not exist in it), registers
    // two hooks writing to a pipe and leaves through Runtime.exit; the parent waits on its own child.
    @trusted private int exitWithHooks(out string seen)
    {
        import core.memory : GC;
        import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
        import core.sys.posix.unistd : _exit, close, fork, pipe, read;

        int[2] ends;
        if (pipe(ends) != 0)
            return -2;
        const child = fork();
        if (child == 0)
        {
            GC.disable();
            close(ends[0]);
            auto rt = Runtime.getRuntime();
            rt.addShutdownHook(new Thread(new Report(ends[1], 'a')));
            auto removed = new Thread(new Report(ends[1], 'x'));
            rt.addShutdownHook(removed);
            rt.removeShutdownHook(removed);
            rt.addShutdownHook(new Thread(new Report(ends[1], 'b')));
            rt.exit(5);
        }
        close(ends[1]);
        char[16] buffer;
        size_t length;
        for (;;)
        {
            const got = read(ends[0], buffer.ptr + length, buffer.length - length);
            if (got <= 0)
                break;
            length += got;
        }
        close(ends[0]);
        seen = buffer[0 .. length].idup;
        int raw;
        waitpid(child, &raw, 0);
        return WIFEXITED(raw) ? WEXITSTATUS(raw) : -1;
    }

    @("Runtime.exit runs every registered hook on a user thread, joins them all, then exits with the status")
    unittest
    {
        string seen;
        assert(exitWithHooks(seen) == 5);
        assert(seen == "aubu" || seen == "buau", seen);
    }
}
