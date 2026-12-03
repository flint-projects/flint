// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Reader` (defaults and `nullReader`), `PipedReader` and `PipedWriter` against the pinned Temurin 21.0.13:
golden/GoldenPipedChars.java runs these steps, in this order, and records golden/piped_chars.tsv.
+/
module piped_chars_test;

import flint.java.io.pipedreader : PipedReader;
import flint.java.io.pipedwriter : PipedWriter;
import flint.java.io.reader : Reader;
import flint.java.io.stringwriter : StringWriter;
import flint.java.io.writer : Writer;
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
            else static if (is(T == bool))
                out_ = f() ? "true" : "false";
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

private string units(scope const(wchar)[] b, int n)
{
    string s = "[";
    foreach (i; 0 .. n)
        s ~= (i == 0 ? "" : ",") ~ (cast(int) b[i]).to!string;
    return s ~ "]";
}

private string readInto(Reader r, int size, int off, int len)
{
    auto b = new wchar[size];
    b[] = 0; // Java's char[] starts zeroed; D's wchar.init is U+FFFF
    const n = r.read(b, off, len);
    return n.to!string ~ " " ~ units(b, off == 0 ? (n < 0 ? 0 : n) : size);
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

private void nullReaderSteps(ref Recorder r)
{
    auto nr = Reader.nullReader();
    r.row!int("null read", () => nr.read());
    r.row!int("null read(b,0,0)", () => nr.read(new wchar[2], 0, 0));
    r.row!int("null read(b,0,2)", () => nr.read(new wchar[2], 0, 2));
    r.row!int("null read bounds", () => nr.read(new wchar[2], 1, 2));
    r.row!bool("null ready", () => nr.ready());
    r.row!long("null skip", () => nr.skip(5));
    r.row!long("null skip negative", () => nr.skip(-1));
    r.row!long("null transferTo", () => nr.transferTo(new StringWriter()));
    r.row!long("null transferTo null", () => nr.transferTo(null));
    r.row!bool("null markSupported", () => nr.markSupported());
    r.row!string("null mark", () { nr.mark(1); return "ok"; });
    r.row!string("null reset", () { nr.reset(); return "ok"; });
    nullReaderClosedSteps(r, nr);
}

private void nullReaderClosedSteps(ref Recorder r, Reader nr)
{
    r.row!string("null close", () { nr.close(); return "ok"; });
    r.row!int("null read closed", () => nr.read());
    r.row!int("null read(b,0,0) closed", () => nr.read(new wchar[2], 0, 0));
    r.row!int("null read bounds closed", () => nr.read(new wchar[2], 1, 2));
    r.row!bool("null ready closed", () => nr.ready());
    r.row!long("null skip closed", () => nr.skip(1));
    r.row!long("null transferTo closed", () => nr.transferTo(new StringWriter()));
    r.row!long("null transferTo null closed", () => nr.transferTo(null));
    r.row!string("null close again", () { nr.close(); return "ok"; });
}

private void unconnectedSteps(ref Recorder r)
{
    r.row!Object("size 0", () => new PipedReader(0));
    r.row!Object("size -1", () => new PipedReader(new PipedWriter(), -1));
    auto lone = new PipedReader();
    r.row!int("read unconnected", () => lone.read());
    r.row!int("read(b) unconnected", () => lone.read(new wchar[2], 5, 1));
    r.row!bool("ready unconnected", () => lone.ready());
    auto loneOut = new PipedWriter();
    r.row!string("write unconnected", () { loneOut.write(cast(dchar) 1); return "ok"; });
    r.row!string("write chars unconnected", () { loneOut.write(new wchar[2], 5, 1); return "ok"; });
    r.row!string("write string unconnected", () { loneOut.write(""); return "ok"; });
    r.row!string("flush unconnected", () { loneOut.flush(); return "ok"; });
    r.row!string("close unconnected", () { loneOut.close(); return "ok"; });
    r.row!string("connect null", () { new PipedWriter().connect(null); return "ok"; });
}

private struct Pipe
{
    PipedReader in_;
    PipedWriter out_;
}

private void bufferSteps(ref Recorder r, ref Pipe p)
{
    p.in_ = new PipedReader(4);
    p.out_ = new PipedWriter(p.in_);
    auto in_ = p.in_, out_ = p.out_;
    r.row!string("connect again", () { out_.connect(new PipedReader()); return "ok"; });
    r.row!string("connect sink again", () { new PipedWriter().connect(in_); return "ok"; });
    r.row!string("in.connect connected", () { in_.connect(new PipedWriter()); return "ok"; });
    r.row!bool("ready empty", () => in_.ready());
    r.row!bool("write 3", () { out_.write("abé"w, 0, 3); return in_.ready(); });
    r.row!int("read 1", () => in_.read());
    r.row!bool("write 2 wraps", () { out_.write("d￿"w, 0, 2); return in_.ready(); });
    r.row!string("read(b,0,8)", () => readInto(in_, 8, 0, 8));
    r.row!bool("ready after drain", () => in_.ready());
    surrogateSteps(r, in_, out_);
}

private void surrogateSteps(ref Recorder r, PipedReader in_, PipedWriter out_)
{
    r.row!int("write int", () { out_.write(cast(dchar) 0x1d11e); return in_.read(); });
    r.row!string("write surrogates", () {
        out_.write(cast(dchar) 0xd834);
        out_.write(cast(dchar) 0xdd1e);
        auto b = new wchar[3];
        b[] = 0;
        const n = in_.read(b, 0, 3);
        return n.to!string ~ " " ~ units(b, 3);
    });
    r.row!string("write string", () { out_.write("xé"); return readInto(in_, 3, 0, 3); });
    r.row!string("write string range", () { out_.write("hello", 1, 3); return readInto(in_, 4, 0, 4); });
    r.row!string("append", () { out_.append('q').append("rs"); return readInto(in_, 4, 0, 4); });
}

private void drainSteps(ref Recorder r, ref Pipe p)
{
    auto in_ = p.in_, out_ = p.out_;
    r.row!bool("write fills", () { out_.write("7890"w, 0, 4); return in_.ready(); });
    r.row!string("read(b,1,2)", () => readInto(in_, 4, 1, 2));
    r.row!int("read(b,0,0)", () => in_.read(new wchar[1], 0, 0));
    r.row!int("read(b,2,2) bounds", () => in_.read(new wchar[3], 2, 2));
    r.row!int("read(b,-1,1) bounds", () => in_.read(new wchar[3], -1, 1));
    r.row!string("write bounds", () { out_.write(new wchar[3], 1, 3); return "ok"; });
    r.row!bool("write zero", () { out_.write(new wchar[3], 3, 0); return in_.ready(); });
    r.row!long("skip 1", () => in_.skip(1));
    r.row!long("skip negative", () => in_.skip(-2));
    r.row!bool("markSupported", () => in_.markSupported());
    r.row!string("mark", () { in_.mark(3); return "ok"; });
    r.row!string("reset", () { in_.reset(); return "ok"; });
    r.row!string("flush", () { out_.flush(); return "ok"; });
}

private void closeSteps(ref Recorder r, ref Pipe p)
{
    auto in_ = p.in_, out_ = p.out_;
    r.row!string("out.close", () { out_.close(); return "ok"; });
    r.row!int("read after writer close", () => in_.read());
    r.row!int("read at end", () => in_.read());
    r.row!int("read(b) at end", () => in_.read(new wchar[2], 0, 2));
    r.row!bool("ready at end", () => in_.ready());
    r.row!string("write after writer close", () { out_.write(cast(dchar) 1); return "ok"; });
    r.row!string("flush after writer close", () { out_.flush(); return "ok"; });
    r.row!string("in.close", () { in_.close(); return "ok"; });
    r.row!int("read after reader close", () => in_.read());
    r.row!bool("ready after reader close", () => in_.ready());
    r.row!string("connect closed reader", () { new PipedWriter().connect(in_); return "ok"; });
    secondPipeSteps(r);
}

private void secondPipeSteps(ref Recorder r)
{
    auto in2 = new PipedReader();
    auto out2 = new PipedWriter();
    r.row!int("connect via reader", () {
        in2.connect(out2);
        out2.write(cast(dchar) '*');
        return in2.read();
    });
    r.row!string("transferTo", () {
        out2.write("transfer");
        out2.close();
        auto w = new StringWriter();
        const n = in2.transferTo(w);
        return n.to!string ~ " " ~ w.toString();
    });
    auto in2b = new PipedReader();
    auto out2b = new PipedWriter(in2b);
    r.row!string("in.close then write", () { in2b.close(); out2b.write(cast(dchar) 1); return "ok"; });
    r.row!string("in.close then flush", () { out2b.flush(); return "ok"; });
    r.row!string("closed writer connect", () {
        auto w = new PipedWriter();
        w.close();
        w.connect(new PipedReader());
        return "ok";
    });
}

private void deadPeerSteps(ref Recorder r)
{
    auto in3 = new PipedReader();
    auto out3 = new PipedWriter(in3);
    runToEnd(() { out3.write("uv"w, 0, 2); });
    r.row!int("dead writer read 1", () => in3.read());
    r.row!bool("dead writer ready", () => in3.ready());
    r.row!int("dead writer read 2", () => in3.read());
    r.row!int("dead writer read 3", () => in3.read());
    r.row!int("dead writer read(b)", () => in3.read(new wchar[2], 0, 2));
    r.row!bool("dead writer ready empty", () => in3.ready());
    auto in4 = new PipedReader();
    auto out4 = new PipedWriter(in4);
    out4.write(cast(dchar) 5);
    runToEnd(() { cast(void) in4.read(); });
    r.row!string("dead reader write", () { out4.write(cast(dchar) 1); return "ok"; });
    r.row!string("dead reader write chars", () { out4.write(new wchar[1], 0, 1); return "ok"; });
    r.row!bool("dead reader ready", () => in4.ready());
}

@("Reader, PipedReader and PipedWriter match Temurin 21.0.13 step by step")
unittest
{
    Recorder r;
    Pipe p;
    nullReaderSteps(r);
    unconnectedSteps(r);
    bufferSteps(r, p);
    drainSteps(r, p);
    closeSteps(r, p);
    deadPeerSteps(r);
    string[] expected;
    foreach (line; lineSplitter(import("piped_chars.tsv")))
        expected ~= line;
    foreach (i, line; r.lines)
    {
        const golden = i < expected.length ? expected[i] : "";
        assert(line == golden, "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ golden ~ "`");
    }
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
}

@("a writer blocks on a full pipe until a reader thread drains it, and the reader sees every unit in order")
unittest
{
    auto in_ = new PipedReader(8);
    auto out_ = new PipedWriter(in_);
    int count;
    auto reader = new Thread(new Task(() {
            for (int c = in_.read(); c >= 0; c = in_.read())
            {
                assert(c == count % 0xD800);
                ++count;
            }
        }));
    reader.start();
    auto chunk = new wchar[100];
    foreach (round; 0 .. 10)
    {
        foreach (i, ref c; chunk)
            c = cast(wchar)((round * 100 + i) % 0xD800);
        out_.write(chunk, 0, 100);
    }
    out_.close();
    reader.join();
    assert(count == 1000);
}

@("a pair split across writes arrives whole, and UTF-8 text arrives as UTF-16")
unittest
{
    auto in_ = new PipedReader();
    auto out_ = new PipedWriter(in_);
    out_.write("a😀b");
    out_.close();
    auto b = new wchar[8];
    const n = in_.read(b, 0, 8);
    assert(n == 4 && b[0 .. 4] == "a😀b"w);
}
