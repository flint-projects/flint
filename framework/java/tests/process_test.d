// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`ProcessBuilder` and `Process` over `flint.os.spawn`, replaying the steps golden/GoldenProcess.java recorded on Temurin
21.0.13 in golden/process.tsv, with the same POSIX tools. One deliberate difference: `exitValue` on a running process
throws `IllegalStateException`, Java's `IllegalThreadStateException` (not ported).
+/
module process_test;

import flint.java.io.file : File;
import flint.java.io.inputstream : InputStream;
import flint.java.lang.process : Process;
import flint.java.lang.processbuilder : ProcessBuilder;
import flint.java.util.concurrent : TimeUnit;
import std.conv : to;
import std.string : lineSplitter, replace;

@safe:

alias Redirect = ProcessBuilder.Redirect;

private struct Rows
{
    string scratch;
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        string result;
        try
        {
            static if (is(T == bool))
                result = f() ? "true" : "false";
            else static if (is(T == string))
                result = f();
            else
                result = f().to!string;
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
            result = "!" ~ label ~ ": " ~ (e.msg is null ? "null" : e.msg);
        }
        lines ~= step ~ "\t" ~ result.replace(scratch, "<dir>");
    }
}

private string all(InputStream input)
{
    return (cast(string) input.readAllBytes().idup).replace("\n", "\\n");
}

private string text(Redirect redirect)
{
    auto file = redirect.file();
    return redirect.toString() ~ " " ~ redirect.type.to!string ~ " " ~ (file is null ? "null" : file.toString());
}

private void redirectRows(ref Rows r)
{
    r.row("PIPE", () => text(Redirect.PIPE));
    r.row("INHERIT", () => text(Redirect.INHERIT));
    r.row("DISCARD", () => text(Redirect.DISCARD));
    auto ab = new File("/a/b");
    r.row("from", () => Redirect.from(ab).toString() ~ " " ~ Redirect.from(ab).type.to!string);
    r.row("to", () => Redirect.to(ab).toString() ~ " " ~ Redirect.to(ab).type.to!string);
    r.row("appendTo", () => Redirect.appendTo(ab).toString() ~ " " ~ Redirect.appendTo(ab).file().toString());
    r.row("from null", () => Redirect.from(null).toString());
    r.row("equals to", () => Redirect.to(new File("/a")) == Redirect.to(new File("/a")));
    r.row("equals to/append", () => Redirect.to(new File("/a")) == Redirect.appendTo(new File("/a")));
    r.row("equals PIPE", () => Redirect.PIPE == Redirect.PIPE);
    r.row("equals DISCARD/to null", () => Redirect.DISCARD == Redirect.to(new File("/dev/null")));
}

private void builderRows(ref Rows r, File input, File output)
{
    auto pb = new ProcessBuilder("echo", "a");
    r.row("command", () => pb.command().toString());
    r.row("directory", () => pb.directory() is null ? "null" : pb.directory().toString());
    r.row("redirects", () => pb.redirectInput().toString() ~ " " ~ pb.redirectOutput()
            .toString() ~ " " ~ pb.redirectError().toString());
    r.row("redirectErrorStream", () => pb.redirectErrorStream());
    r.row("redirectInput to", () { pb.redirectInput(Redirect.to(output)); return "ok"; });
    r.row("redirectInput append", () { pb.redirectInput(Redirect.appendTo(output)); return "ok"; });
    r.row("redirectInput DISCARD", () { pb.redirectInput(Redirect.DISCARD); return "ok"; });
    r.row("redirectOutput from", () { pb.redirectOutput(Redirect.from(input)); return "ok"; });
    r.row("redirectError from", () { pb.redirectError(Redirect.from(input)); return "ok"; });
    r.row("inheritIO", () {
        pb.inheritIO();
        return pb.redirectInput().toString() ~ " " ~ pb.redirectOutput().toString() ~ " " ~ pb.redirectError()
            .toString();
    });
}

private void commandRows(ref Rows r)
{
    import flint.java.util.arraylist : ArrayList;
    import flint.java.util.list : List;

    auto xy = new ArrayList!string;
    xy.add("x");
    xy.add("y");
    r.row("command list", () => new ProcessBuilder(cast(List!string) xy).command().toString());
    r.row("command(String...)", () => new ProcessBuilder().command("p", "q").command().toString());
    r.row("command null list", () { new ProcessBuilder(cast(List!string) null); return "ok"; });
}

private void failureRows(ref Rows r, File missing)
{
    r.row("start empty", () { new ProcessBuilder().start(); return "ok"; });
    r.row("start missing", () {
        new ProcessBuilder("/nonexistent/flint-no-such-program").start();
        return "ok";
    });
    auto noDir = new File("/nonexistent/flint-dir");
    r.row("start missing dir", () { new ProcessBuilder("true").directory(noDir).start(); return "ok"; });
    r.row("start NUL", () { new ProcessBuilder("tr\0ue").start(); return "ok"; });
    r.row("start missing input", () {
        new ProcessBuilder("cat").redirectInput(missing).start();
        return "ok";
    });
    r.row("start missing output", () {
        new ProcessBuilder("echo").redirectOutput(missing).start();
        return "ok";
    });
}

private void streamRows(ref Rows r, File input, File output)
{
    import std.file : readText;

    r.row("echo", () {
        auto p = new ProcessBuilder("echo", "hello", "world").start();
        const s = all(p.getInputStream());
        return s ~ " " ~ p.waitFor().to!string ~ " " ~ p.exitValue().to!string ~ " " ~ p.isAlive().to!string;
    });
    r.row("exit 3", () => new ProcessBuilder("sh", "-c", "exit 3").start().waitFor());
    r.row("stderr", () {
        auto p = new ProcessBuilder("sh", "-c", "echo out; echo err 1>&2").start();
        return all(p.getInputStream()) ~ "|" ~ all(p.getErrorStream()) ~ "|" ~ p.waitFor().to!string;
    });
    r.row("merged", () {
        auto p = new ProcessBuilder("sh", "-c", "echo out; echo err 1>&2").redirectErrorStream(true).start();
        return all(p.getInputStream()) ~ "|" ~ all(p.getErrorStream()) ~ "|" ~ p.waitFor().to!string;
    });
    r.row("stdin", () {
        auto p = new ProcessBuilder("cat").start();
        auto o = p.getOutputStream();
        o.write(cast(const(ubyte)[]) "piped\n");
        o.close();
        return all(p.getInputStream()) ~ " " ~ p.waitFor().to!string;
    });
    r.row("file in, file out", () {
        auto p = new ProcessBuilder("cat").redirectInput(input).redirectOutput(output).start();
        const c = p.waitFor();
        return c.to!string ~ " " ~ readText(output.toString()).replace("\n",
            "\\n") ~ " " ~ p.getInputStream().read().to!string ~ " " ~ p.getInputStream().available().to!string;
    });
    r.row("append", () {
        const c = new ProcessBuilder("echo", "more").redirectOutput(Redirect.appendTo(output)).start().waitFor();
        return c.to!string ~ " " ~ readText(output.toString()).replace("\n", "\\n");
    });
}

private void lifecycleRows(ref Rows r, File input)
{
    r.row("discard", () {
        auto p = new ProcessBuilder("echo", "gone").redirectOutput(Redirect.DISCARD).start();
        return p.waitFor().to!string ~ " " ~ p.getInputStream().read().to!string;
    });
    r.row("null output stream", () {
        auto p = new ProcessBuilder("true").redirectInput(input).start();
        p.waitFor();
        p.getOutputStream().write(1);
        return "wrote";
    });
    r.row("directory", () {
        auto p = new ProcessBuilder("pwd").directory(new File("/")).start();
        return all(p.getInputStream()) ~ " " ~ p.waitFor().to!string;
    });
    r.row("environment", () {
        auto b = new ProcessBuilder("/bin/sh", "-c", "echo \"$FLINT_A:$FLINT_B\"");
        b.environment().put("FLINT_A", "x");
        b.environment().remove("FLINT_B");
        auto p = b.start();
        return all(p.getInputStream()) ~ " " ~ p.waitFor().to!string;
    });
    r.row("environment cleared", () {
        auto b = new ProcessBuilder("/bin/sh", "-c", "echo \"[$HOME]\"");
        b.environment().clear();
        auto p = b.start();
        return all(p.getInputStream()) ~ " " ~ p.waitFor().to!string;
    });
}

private void exitRows(ref Rows r)
{
    r.row("exitValue running", () {
        auto p = new ProcessBuilder("sleep", "5").start();
        scope (exit)
            p.destroyForcibly().waitFor();
        return p.exitValue();
    });
    r.row("timed wait", () {
        auto p = new ProcessBuilder("sleep", "5").start();
        const b = p.waitFor(20, TimeUnit.MILLISECONDS);
        p.destroy();
        return b.to!string ~ " " ~ p.waitFor().to!string ~ " " ~ p.isAlive().to!string;
    });
    r.row("destroyForcibly", () {
        auto p = new ProcessBuilder("sleep", "5").start();
        return (p.destroyForcibly() is p).to!string ~ " " ~ p.waitFor().to!string;
    });
    r.row("timed wait done", () {
        auto p = new ProcessBuilder("true").start();
        p.waitFor();
        return p.waitFor(0, TimeUnit.SECONDS).to!string ~ " " ~ p.waitFor(-1, TimeUnit.SECONDS).to!string;
    });
    r.row("supportsNormalTermination", () => new ProcessBuilder("true").start().supportsNormalTermination());
    r.row("pid", () => new ProcessBuilder("true").start().pid() > 0);
}

// SAFETY: test helper; Object.toString is @system, ProcessImpl's override only formats integers.
private string describe(Process process) @trusted
{
    return process.toString();
}

private string maskPid(string s)
{
    import std.string : indexOf;

    const start = s.indexOf("pid=") + 4;
    size_t end = start;
    while (end < s.length && s[end] >= '0' && s[end] <= '9')
        ++end;
    return s[0 .. start] ~ "N" ~ s[end .. $];
}

private void textRows(ref Rows r)
{
    r.row("toString", () {
        auto p = new ProcessBuilder("sh", "-c", "exit 7").start();
        p.waitFor();
        return maskPid(describe(p));
    });
    r.row("toString running", () {
        auto p = new ProcessBuilder("sleep", "5").start();
        const s = maskPid(describe(p));
        p.destroyForcibly().waitFor();
        return s;
    });
    r.row("stream after destroy", () {
        auto p = new ProcessBuilder("sleep", "5").start();
        p.destroy();
        p.waitFor();
        return p.getInputStream().read();
    });
}

@("ProcessBuilder and Process match Temurin 21.0.13 step by step")
unittest
{
    import std.file : mkdirRecurse, rmdirRecurse, tempDir, write;
    import std.path : buildPath;
    import std.process : thisProcessID;

    Rows r;
    r.scratch = buildPath(tempDir, "flint-process-test-" ~ thisProcessID.to!string);
    mkdirRecurse(r.scratch);
    scope (exit)
        rmdirRecurse(r.scratch);
    auto input = new File(r.scratch, "in.txt");
    write(input.toString(), "from file\n");
    auto output = new File(r.scratch, "out.txt");
    auto missing = new File(r.scratch, "missing/x.txt");
    redirectRows(r);
    builderRows(r, input, output);
    commandRows(r);
    failureRows(r, missing);
    streamRows(r, input, output);
    lifecycleRows(r, input);
    exitRows(r);
    textRows(r);

    string[] expected;
    foreach (line; lineSplitter(import("process.tsv")))
        expected ~= line;
    // exitValue on a running process: the facade's IllegalStateException stands in for IllegalThreadStateException.
    foreach (ref line; expected)
        line = line.replace("!IllegalThreadStateException:", "!IllegalStateException:");
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("Runtime.exec starts a command array with a replaced environment and a working directory")
unittest
{
    import flint.java.lang.runtime : Runtime;

    auto rt = Runtime.getRuntime();
    auto echo = rt.exec(["echo", "x"]);
    assert(all(echo.getInputStream()) == "x\\n" && echo.waitFor() == 0);
    string[] envp = ["FLINT_E=1", "=skipped", "BROKEN"];
    auto env = rt.exec(["/bin/sh", "-c", "echo \"$FLINT_E:$HOME\""], envp);
    assert(all(env.getInputStream()) == "1:\\n" && env.waitFor() == 0);
    auto pwd = rt.exec(["pwd"], null, new File("/"));
    assert(all(pwd.getInputStream()) == "/\\n" && pwd.waitFor() == 0);
}
