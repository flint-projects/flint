// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`PipedInputStream` and `PipedOutputStream` against the pinned Temurin 21.0.13: golden/GoldenPipes.java runs these
steps and records golden/pipes.tsv. Blocking between live threads, which no golden can time, is an original test.
+/
module pipes_test;

import flint.java.io.pipedinputstream : PipedInputStream;
import flint.java.io.pipedoutputstream : PipedOutputStream;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private struct Recorder
{
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        string out_;
        try
        {
            static if (is(T : Object))
                out_ = f() is null ? "null" : "object";
            else
                out_ = f().to!string;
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
            out_ = "!" ~ label ~ ": " ~ (e.msg is null ? "null" : e.msg);
        }
        lines ~= step ~ "\t" ~ out_;
    }
}

private string bytes(scope const(ubyte)[] b, int n)
{
    string s = "[";
    foreach (i; 0 .. n)
        s ~= (i == 0 ? "" : ",") ~ b[i].to!string;
    return s ~ "]";
}

private final class Task : Runnable
{
    private void delegate() @safe body_;

    this(void delegate() @safe body_)
    {
        this.body_ = body_;
    }

    void run()
    {
        body_();
    }
}

private void runToEnd(void delegate() @safe body_)
{
    auto thread = new Thread(new Task(body_));
    thread.start();
    thread.join();
}

private void unconnectedSteps(ref Recorder r)
{
    r.row!Object("size 0", () => new PipedInputStream(0));
    r.row!Object("size -1", () => new PipedInputStream(new PipedOutputStream(), -1));
    auto lone = new PipedInputStream();
    r.row!int("read unconnected", () => lone.read());
    r.row!int("available unconnected", () => lone.available());
    auto loneOut = new PipedOutputStream();
    r.row!string("write unconnected", () { loneOut.write(1); return "ok"; });
    r.row!string("write bytes unconnected", () { loneOut.write(new ubyte[2], 5, 1); return "ok"; });
    r.row!string("flush unconnected", () { loneOut.flush(); return "ok"; });
    r.row!string("close unconnected", () { loneOut.close(); return "ok"; });
}

private struct Pipe
{
    PipedInputStream in_;
    PipedOutputStream out_;
}

private void bufferSteps(ref Recorder r, ref Pipe p)
{
    p.in_ = new PipedInputStream(4);
    p.out_ = new PipedOutputStream(p.in_);
    auto in_ = p.in_, out_ = p.out_;
    r.row!string("connect again", () { out_.connect(new PipedInputStream()); return "ok"; });
    r.row!string("connect sink again", () { new PipedOutputStream().connect(in_); return "ok"; });
    r.row!string("in.connect connected", () { in_.connect(new PipedOutputStream()); return "ok"; });
    r.row!int("available empty", () => in_.available());
    r.row!int("write 3", () { out_.write([cast(ubyte) 1, 2, 0xff], 0, 3); return in_.available(); });
    r.row!int("read 1", () => in_.read());
    r.row!int("write 2 wraps", () { out_.write([cast(ubyte) 4, 5], 0, 2); return in_.available(); });
    r.row!string("read(b,0,8)", () {
        auto b = new ubyte[8];
        const n = in_.read(b, 0, 8);
        return n.to!string ~ " " ~ bytes(b, n);
    });
    r.row!int("available after drain", () => in_.available());
    r.row!int("write int", () { out_.write(0x1ab); return in_.available(); });
}

private void drainSteps(ref Recorder r, ref Pipe p)
{
    auto in_ = p.in_, out_ = p.out_;
    r.row!int("write fills", () { out_.write([cast(ubyte) 7, 8, 9], 0, 3); return in_.available(); });
    r.row!string("read(b,1,2)", () {
        auto b = new ubyte[4];
        const n = in_.read(b, 1, 2);
        return n.to!string ~ " " ~ bytes(b, 4);
    });
    r.row!int("read(b,0,0)", () => in_.read(new ubyte[1], 0, 0));
    r.row!int("read(b,2,2) bounds", () => in_.read(new ubyte[3], 2, 2));
    r.row!int("read(b,-1,1) bounds", () => in_.read(new ubyte[3], -1, 1));
    r.row!string("write bounds", () { out_.write(new ubyte[3], 1, 3); return "ok"; });
    r.row!int("write zero", () { out_.write(new ubyte[3], 3, 0); return in_.available(); });
    r.row!string("flush", () { out_.flush(); return "ok"; });
    r.row!string("out.close", () { out_.close(); return "ok"; });
}

private void closeSteps(ref Recorder r, ref Pipe p)
{
    auto in_ = p.in_, out_ = p.out_;
    r.row!int("read after writer close 1", () => in_.read());
    r.row!int("read after writer close 2", () => in_.read());
    r.row!int("read at end", () => in_.read());
    r.row!int("read(b) at end", () => in_.read(new ubyte[2], 0, 2));
    r.row!string("write after writer close", () { out_.write(1); return "ok"; });
    r.row!string("in.close", () { in_.close(); return "ok"; });
    r.row!int("read after reader close", () => in_.read());
    r.row!int("available after reader close", () => in_.available());
    auto in2 = new PipedInputStream();
    auto out2 = new PipedOutputStream();
    r.row!int("connect via input", () { in2.connect(out2); out2.write(42); return in2.read(); });
    r.row!string("in2.close then write", () { in2.close(); out2.write(1); return "ok"; });
}

private void deadPeerSteps(ref Recorder r)
{
    auto in3 = new PipedInputStream();
    auto out3 = new PipedOutputStream(in3);
    runToEnd(() { out3.write([cast(ubyte) 10, 20], 0, 2); });
    r.row!int("dead writer read 1", () => in3.read());
    r.row!int("dead writer read 2", () => in3.read());
    r.row!int("dead writer read 3", () => in3.read());
    r.row!int("dead writer read(b)", () => in3.read(new ubyte[2], 0, 2));
    auto in4 = new PipedInputStream();
    auto out4 = new PipedOutputStream(in4);
    out4.write(5);
    runToEnd(() { cast(void) in4.read(); });
    r.row!string("dead reader write", () { out4.write(1); return "ok"; });
    r.row!string("dead reader write bytes", () { out4.write(new ubyte[1], 0, 1); return "ok"; });
    r.row!int("dead reader available", () => in4.available());
}

@("piped streams match Temurin 21.0.13 step by step")
unittest
{
    Recorder r;
    Pipe p;
    unconnectedSteps(r);
    bufferSteps(r, p);
    drainSteps(r, p);
    closeSteps(r, p);
    deadPeerSteps(r);
    string[] expected;
    foreach (line; lineSplitter(import("pipes.tsv")))
        expected ~= line;
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("a writer blocks on a full pipe until a reader thread drains it, and the reader sees every byte in order")
unittest
{
    auto in_ = new PipedInputStream(8);
    auto out_ = new PipedOutputStream(in_);
    int sum, count;
    auto reader = new Thread(new Task(() {
            for (int c = in_.read(); c >= 0; c = in_.read())
            {
                assert(c == count % 256);
                sum += c;
                ++count;
            }
        }));
    reader.start();
    auto chunk = new ubyte[100];
    foreach (round; 0 .. 10)
    {
        foreach (i, ref b; chunk)
            b = cast(ubyte)((round * 100 + i) % 256);
        out_.write(chunk, 0, 100);
    }
    out_.close();
    reader.join();
    assert(count == 1000);
}
