// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`FileChannel`, `FileLock` and `Channels` against the pinned Temurin 21.0.13: golden/GoldenFileChannels.java runs these
steps, in this order, over files in a fresh temporary directory and records golden/file_channels.tsv.
+/
module file_channels_test;

import flint.java.io.bytearrayinputstream : ByteArrayInputStream;
import flint.java.io.bytearrayoutputstream : ByteArrayOutputStream;
import flint.java.io.fileinputstream : FileInputStream;
import flint.java.io.fileoutputstream : FileOutputStream;
import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.io.randomaccessfile : RandomAccessFile;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.channels : Channels;
import flint.java.nio.channels.filechannel : FileChannel, getChannel;
import flint.java.nio.channels.filelock : FileLock;
import flint.java.nio.channels.readablebytechannel : ReadableByteChannel;
import flint.java.nio.channels.writablebytechannel : WritableByteChannel;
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
            static if (is(T == bool))
                out_ = f() ? "true" : "false";
            else static if (is(T : Object))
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

private string text(ByteBuffer b)
{
    b.flip();
    auto a = new byte[b.remaining()];
    b.get(a);
    return cast(string) a.idup;
}

private ByteBuffer of(string s)
{
    return ByteBuffer.wrap(cast(byte[]) s.dup);
}

private struct Steps
{
    Recorder r;
    string dir, rp, op;
    RandomAccessFile raf;
    FileChannel fc, oc, ic, ac;
    FileOutputStream fos, app;
    FileInputStream fis;
    FileLock lock, part;

    void positions()
    {
        import std.file : mkdirRecurse, tempDir;
        import std.path : buildPath;
        import std.process : thisProcessID;

        dir = buildPath(tempDir(), "flint-golden-fc-" ~ thisProcessID.to!string);
        mkdirRecurse(dir);
        rp = dir ~ "/r.bin";
        op = dir ~ "/o.bin";
        raf = new RandomAccessFile(rp, "rw");
        fc = raf.getChannel();
        r.row!bool("same channel", () => raf.getChannel() is fc);
        r.row!bool("isOpen", () => fc.isOpen());
        r.row!long("position new", () => fc.position());
        r.row!int("write", () => fc.write(of("hello world")));
        r.row!string("position after write", () => fc.position().to!string ~ " " ~ raf.getFilePointer().to!string);
        r.row!long("size", () => fc.size());
        r.row!long("raf seek moves channel", () { raf.seek(2); return fc.position(); });
        r.row!string("read 4", () {
            auto b = ByteBuffer.allocate(4);
            const n = fc.read(b);
            return n.to!string ~ " " ~ text(b) ~ " " ~ fc.position().to!string;
        });
        r.row!int("read full buffer", () => fc.read(ByteBuffer.allocate(0)));
    }

    void positional()
    {
        r.row!string("read at 6", () {
            auto b = ByteBuffer.allocate(5);
            const n = fc.read(b, 6);
            return n.to!string ~ " " ~ text(b) ~ " " ~ fc.position().to!string;
        });
        r.row!int("read at end", () => fc.read(ByteBuffer.allocate(3), 11));
        r.row!int("read past end", () => fc.read(ByteBuffer.allocate(3), 100));
        r.row!int("read at -1", () => fc.read(ByteBuffer.allocate(3), -1));
        r.row!string("write at 13", () => fc.write(of("!!"), 13).to!string ~ " " ~ fc.size()
                .to!string ~ " " ~ fc.position().to!string);
        r.row!int("write at -1", () => fc.write(of("x"), -1));
        r.row!Object("position(-1)", () => fc.position(-1));
        r.row!int("position(20) read", () { fc.position(20); return fc.read(ByteBuffer.allocate(2)); });
    }

    void vectors()
    {
        r.row!string("gather", () {
            fc.position(0);
            return fc.write([of("ab"), of("cd"), of("ef")], 1, 2).to!string ~ " " ~ fc.position().to!string;
        });
        r.row!long("gather bounds", () => fc.write(new ByteBuffer[2], 1, 2));
        r.row!string("scatter", () {
            fc.position(0);
            auto x = ByteBuffer.allocate(2), y = ByteBuffer.allocate(3);
            const n = fc.read([x, y]);
            return n.to!string ~ " " ~ text(x) ~ "|" ~ text(y);
        });
        r.row!long("scatter bounds", () => fc.read(new ByteBuffer[1], -1, 1));
        r.row!long("truncate longer", () => fc.truncate(100).size());
        r.row!string("truncate 8", () {
            fc.position(12);
            return fc.truncate(8).size().to!string ~ " " ~ fc.position().to!string;
        });
        r.row!Object("truncate -1", () => fc.truncate(-1));
        r.row!string("force", () { fc.force(true); fc.force(false); return "ok"; });
    }

    void transfers()
    {
        fos = new FileOutputStream(op);
        oc = fos.getChannel();
        r.row!string("transferTo", () => fc.transferTo(1, 5, oc).to!string ~ " " ~ oc.size()
                .to!string ~ " " ~ fc.position().to!string);
        r.row!long("transferTo past end", () => fc.transferTo(50, 5, oc));
        r.row!long("transferTo negative", () => fc.transferTo(-1, 5, oc));
        r.row!string("transferFrom",
                () => fc.transferFrom(Channels.newChannel(new ByteArrayInputStream(cast(ubyte[]) "XYZ".dup)),
                    2, 10).to!string ~ " " ~ fc.size().to!string);
        r.row!long("transferFrom past size",
                () => fc.transferFrom(Channels.newChannel(new ByteArrayInputStream(cast(ubyte[]) "Q".dup)), 50, 1));
        r.row!int("output read", () => oc.read(ByteBuffer.allocate(1)));
        r.row!int("output read at", () => oc.read(ByteBuffer.allocate(1), 0));
        r.row!Object("output lock shared", () => oc.lock(0, 1, true));
        r.row!long("output truncate", () => oc.truncate(2).size());
    }

    void locks()
    {
        lock = fc.tryLock();
        r.row!string("tryLock", () => lock.isValid().to!string ~ " " ~ lock.position()
                .to!string ~ " " ~ lock.size().to!string ~ " " ~ lock.isShared().to!string);
        r.row!bool("lock channel", () => lock.channel() is fc && lock.acquiredBy() is fc);
        r.row!Object("overlapping tryLock", () => fc.tryLock(5, 1, false));
        r.row!Object("overlapping lock", () => fc.lock(0, 0, true));
        r.row!string("overlaps", () => lock.overlaps(0, 1)
                .to!string ~ " " ~ lock.overlaps(long.max - 1, 1).to!string ~ " " ~ lock.overlaps(5, -1).to!string);
        r.row!bool("release", () { lock.release(); return lock.isValid(); });
        r.row!bool("release again", () { lock.release(); return lock.isValid(); });
        part = fc.lock(4, 0, false);
        r.row!string("lock to end", () => part.position().to!string ~ " " ~ part.size()
                .to!string ~ " " ~ part.isShared().to!string);
        r.row!string("lock other region", () {
            auto x = fc.tryLock(0, 4, true);
            const v = x.isValid();
            x.close();
            return v.to!string ~ " " ~ x.isValid().to!string;
        });
        r.row!Object("lock negative", () => fc.lock(-1, 1, false));
    }

    void inputs()
    {
        fis = new FileInputStream(rp);
        ic = fis.getChannel();
        r.row!int("input write", () => ic.write(of("x")));
        r.row!int("input write at", () => ic.write(of("x"), 0));
        r.row!Object("input truncate", () => ic.truncate(0));
        r.row!Object("input lock exclusive", () => ic.tryLock());
        r.row!string("input read", () {
            auto b = ByteBuffer.allocate(3);
            ic.read(b);
            return text(b) ~ " " ~ fis.read().to!string;
        });
        r.row!long("input transferTo closed target", () {
            auto w = Channels.newChannel(new ByteArrayOutputStream());
            w.close();
            return ic.transferTo(0, 1, w);
        });
        r.row!bool("newChannel(fis) is getChannel", () => Channels.newChannel(fis) is ic);
        r.row!bool("stream close closes channel", () { fis.close(); return ic.isOpen(); });
        r.row!int("closed channel read", () => ic.read(ByteBuffer.allocate(1)));
        r.row!long("closed channel position", () => ic.position());
        r.row!bool("getChannel after close", () => fis.getChannel().isOpen());
    }

    void closes()
    {
        r.row!int("channel close closes stream", () { fc.close(); return raf.read(); });
        r.row!string("release after close", () { part.release(); return "ok"; });
        r.row!bool("lock valid after close", () => part.isValid());
        r.row!long("closed size", () => fc.size());
        r.row!bool("close again", () { fc.close(); return fc.isOpen(); });
        app = new FileOutputStream(op, true);
        ac = app.getChannel();
        r.row!string("append position", () => ac.position().to!string ~ " " ~ ac.size().to!string);
        r.row!string("append write", () {
            ac.position(0);
            ac.write(of("++"));
            return ac.size().to!string ~ " " ~ ac.position().to!string;
        });
        app.close();
    }

    void adapters()
    {
        r.row!string("newInputStream", () {
            auto in_ = Channels.newInputStream(new RandomAccessFile(op, "r").getChannel());
            const first = in_.read();
            const avail = in_.available();
            auto b = new ubyte[10];
            const n = in_.read(b, 0, 10);
            in_.close();
            return first.to!string ~ " " ~ avail.to!string ~ " " ~ n.to!string ~ " " ~ in_.read().to!string;
        });
        r.row!string("newOutputStream", () {
            auto w = new RandomAccessFile(op, "rw");
            auto out_ = Channels.newOutputStream(w.getChannel());
            out_.write('Z');
            out_.write(cast(const(ubyte)[]) "ab", 0, 2);
            const len = w.length();
            out_.close();
            return len.to!string ~ " " ~ w.getFD().valid().to!string;
        });
        r.row!string("newChannel(byte input)", () {
            auto ch = Channels.newChannel(new ByteArrayInputStream(cast(ubyte[]) "abcdef".dup));
            auto b = ByteBuffer.allocate(4);
            const n = ch.read(b);
            auto c = ByteBuffer.allocate(4);
            const m = ch.read(c);
            const e = ch.read(ByteBuffer.allocate(4));
            return n.to!string ~ " " ~ m.to!string ~ " " ~ e.to!string ~ " " ~ text(c);
        });
    }

    void nulls()
    {
        r.row!string("newChannel(byte output)", () {
            auto bo = new ByteArrayOutputStream();
            auto ch = Channels.newChannel(bo);
            const n = ch.write(of("xyz"));
            ch.close();
            return n.to!string ~ " " ~ bo.toString() ~ " " ~ ch.isOpen().to!string;
        });
        r.row!int("closed byte channel", () {
            auto ch = Channels.newChannel(new ByteArrayInputStream(new ubyte[1]));
            ch.close();
            return ch.read(ByteBuffer.allocate(1));
        });
        r.row!Object("newInputStream null", () => Channels.newInputStream(cast(ReadableByteChannel) null));
        r.row!Object("newOutputStream null", () => Channels.newOutputStream(cast(WritableByteChannel) null));
        r.row!Object("newChannel null in", () => cast(Object) Channels.newChannel(cast(InputStream) null));
        r.row!Object("newChannel null out", () => cast(Object) Channels.newChannel(cast(OutputStream) null));
    }
}

@("FileChannel, FileLock and Channels match Temurin 21.0.13 step by step")
unittest
{
    import std.file : remove, rmdir;

    Steps s;
    s.positions();
    s.positional();
    s.vectors();
    s.transfers();
    s.locks();
    s.inputs();
    s.closes();
    s.adapters();
    s.nulls();
    remove(s.rp);
    remove(s.op);
    rmdir(s.dir);
    string[] expected;
    foreach (line; lineSplitter(import("file_channels.tsv")))
        expected ~= line;
    auto lines = s.r.lines;
    assert(lines.length == expected.length, lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}
