// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`FileChannel.open` and `FileChannel.map` against the pinned Temurin 21.0.13: golden/GoldenFileChannelOpenMap.java runs
these steps, in this order, over files in a fresh temporary directory and records golden/file_channel_open_map.tsv
(the directory written as $DIR).
+/
module file_channel_open_map_test;

import flint.java.io.fileinputstream : FileInputStream;
import flint.java.io.randomaccessfile : RandomAccessFile;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.filechannel : FileChannel, getChannel;
import flint.java.nio.file.linkoption : LinkOption;
import flint.java.nio.file.path : Path;
import flint.java.nio.file.standardopenoption : StandardOpenOption;
import flint.java.nio.mappedbytebuffer : MappedByteBuffer;
import std.array : replace;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private alias MapMode = FileChannel.MapMode;
private enum READ = StandardOpenOption.READ, WRITE = StandardOpenOption.WRITE,
        APPEND = StandardOpenOption.APPEND, TRUNCATE_EXISTING
        = StandardOpenOption.TRUNCATE_EXISTING, CREATE = StandardOpenOption.CREATE,
        CREATE_NEW = StandardOpenOption.CREATE_NEW,
        DELETE_ON_CLOSE = StandardOpenOption.DELETE_ON_CLOSE,
        SPARSE = StandardOpenOption.SPARSE, SYNC = StandardOpenOption.SYNC, DSYNC = StandardOpenOption.DSYNC;

private string text(ByteBuffer b)
{
    auto a = new byte[b.remaining()];
    b.duplicate().get(a);
    return cast(string) a.idup;
}

private ByteBuffer of(string s)
{
    return ByteBuffer.wrap(cast(byte[]) s.dup);
}

private string content(Path p)
{
    import std.file : read;

    return cast(string) read(p.toString()).idup;
}

private string str(T)(T value)
{
    static if (is(T == bool))
        return value ? "true" : "false";
    else static if (is(T : ByteBuffer))
        return value is null ? "null" : value.toString();
    else static if (is(T : Object))
        return value is null ? "null" : "object";
    else
        return value.to!string;
}

private struct Steps
{
    string[] lines;
    string dir;
    Path a, b, d, link;
    FileChannel ch;
    MappedByteBuffer mb, mw;

    void row(string step, scope string delegate() @safe f)
    {
        string out_;
        try
            out_ = f();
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
        lines ~= step ~ "\t" ~ out_.replace(dir, "$DIR");
    }

    void setUp()
    {
        import std.file : mkdirRecurse, rmdirRecurse, exists, tempDir;
        import std.path : buildPath;
        import std.process : thisProcessID;

        dir = buildPath(tempDir(), "flint-golden-fcom-" ~ thisProcessID.to!string);
        if (exists(dir))
            rmdirRecurse(dir);
        mkdirRecurse(buildPath(dir, "d"));
        a = Path.of(dir, "a.bin");
        b = Path.of(dir, "b.bin");
        d = Path.of(dir, "d");
        link = Path.of(dir, "link");
    }

    void opens()
    {
        row("open missing", () => str(FileChannel.open(a)));
        row("open missing write", () => str(FileChannel.open(a, WRITE)));
        row("open READ APPEND", () => str(FileChannel.open(a, READ, APPEND)));
        row("open APPEND TRUNCATE", () => str(FileChannel.open(a, APPEND, TRUNCATE_EXISTING)));
        row("create new", () {
            ch = FileChannel.open(a, CREATE_NEW, WRITE);
            return str(ch.size()) ~ " " ~ str(ch.isOpen());
        });
        row("create new write", () => str(ch.write(of("hello world"))) ~ " " ~ str(ch.position()));
        row("create new read", () => str(ch.read(ByteBuffer.allocate(4))));
        row("close", () { ch.close(); return str(ch.isOpen()); });
        row("closed size", () => str(ch.size()));
        row("closed close", () { ch.close(); return "ok"; });
        row("create new exists", () => str(FileChannel.open(a, CREATE_NEW, WRITE)));
        row("create new no write", () {
            auto c = FileChannel.open(b, CREATE_NEW);
            scope (exit)
                c.close();
            return str(c.size());
        });
        row("create new dot", () => str(FileChannel.open(Path.of(dir, "."), CREATE_NEW, WRITE)));
    }

    void openModes()
    {
        row("create existing", () {
            auto c = FileChannel.open(a, CREATE, WRITE);
            scope (exit)
                c.close();
            return str(c.size());
        });
        row("default read", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            auto x = ByteBuffer.allocate(5);
            c.read(x);
            x.flip();
            return text(x) ~ " " ~ str(c.position());
        });
        row("default not writable", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            return str(c.write(of("x")));
        });
        row("write not readable", () {
            auto c = FileChannel.open(a, WRITE);
            scope (exit)
                c.close();
            return str(c.read(ByteBuffer.allocate(1)));
        });
        row("append", () {
            auto c = FileChannel.open(a, APPEND);
            scope (exit)
                c.close();
            const p = c.position();
            const n = c.write(of("!"));
            return str(p) ~ " " ~ str(n) ~ " " ~ str(c.size()) ~ " " ~ content(a);
        });
        row("append write position", () {
            auto c = FileChannel.open(a, WRITE, APPEND);
            scope (exit)
                c.close();
            c.position(0);
            c.write(of("?"));
            return str(c.position()) ~ " " ~ content(a);
        });
        row("read write", () {
            auto c = FileChannel.open(a, READ, WRITE);
            scope (exit)
                c.close();
            c.write(of("J"));
            c.position(6);
            auto x = ByteBuffer.allocate(5);
            c.read(x);
            x.flip();
            return text(x) ~ " " ~ content(a);
        });
    }

    void openFiles()
    {
        row("sparse sync dsync", () {
            auto c = FileChannel.open(b, WRITE, SPARSE, SYNC, DSYNC);
            scope (exit)
                c.close();
            return str(c.write(of("abc"))) ~ " " ~ content(b);
        });
        row("truncate existing", () {
            auto c = FileChannel.open(b, WRITE, TRUNCATE_EXISTING);
            scope (exit)
                c.close();
            return str(c.size());
        });
        row("truncate existing read", () {
            import std.file : write;

            write(b.toString(), "xyz");
            auto c = FileChannel.open(b, READ, TRUNCATE_EXISTING);
            scope (exit)
                c.close();
            return str(c.size());
        });
        row("directory read", () {
            auto c = FileChannel.open(d);
            scope (exit)
                c.close();
            return str(c.read(ByteBuffer.allocate(1)));
        });
        row("directory write", () => str(FileChannel.open(d, WRITE)));
        row("directory create new", () => str(FileChannel.open(d, CREATE_NEW, WRITE)));
        row("missing parent", () => str(FileChannel.open(Path.of(dir, "nope", "x"), CREATE, WRITE)));
        row("not a directory", () => str(FileChannel.open(Path.of(dir, "a.bin", "x"), READ)));
    }

    void openLinks()
    {
        row("symlink", () {
            import std.file : symlink;

            symlink(a.toString(), link.toString());
            auto c = FileChannel.open(link);
            scope (exit)
                c.close();
            return str(c.size());
        });
        row("symlink nofollow", () => str(FileChannel.open(link, READ, LinkOption.NOFOLLOW_LINKS)));
        row("symlink delete on close", () => str(FileChannel.open(link, READ, DELETE_ON_CLOSE)));
        row("delete on close", () {
            import std.file : exists;

            auto c = FileChannel.open(b, READ, WRITE, DELETE_ON_CLOSE);
            scope (exit)
                c.close();
            const gone = !exists(b.toString());
            c.write(of("still"));
            c.position(0);
            auto x = ByteBuffer.allocate(5);
            c.read(x);
            x.flip();
            return str(gone) ~ " " ~ text(x);
        });
    }

    void maps()
    {
        row("map open", () { ch = FileChannel.open(a, READ, WRITE); return str(ch.size()); });
        row("map read only", () {
            mb = ch.map(MapMode.READ_ONLY, 0, 12);
            return str(mb) ~ " " ~ text(mb);
        });
        row("map read only flags", () => str(mb.isDirect()) ~ " " ~ str(mb.isReadOnly()) ~ " " ~ str(
                mb.hasArray()) ~ " " ~ str(mb.isLoaded()));
        row("map read only put", () => str(mb.put(cast(byte) 1)));
        row("map read only array", () => str(mb.array()));
        row("map read only arrayOffset", () => str(mb.arrayOffset()));
        row("map read only compact", () => str(mb.compact()));
        row("map read only force", () => str(mb.force() is mb));
    }

    void mapViews()
    {
        row("map get", () {
            const g = mb.get();
            return str(g) ~ " " ~ str(mb.get(6)) ~ " " ~ str(mb.getInt(1)) ~ " " ~ str(mb.position());
        });
        row("map slice", () {
            auto s = mb.slice();
            return str(s) ~ " " ~ text(s) ~ " " ~ str(s.isReadOnly());
        });
        row("map slice range", () { auto s = mb.slice(6, 5); return str(s) ~ " " ~ text(s); });
        row("map slice range bad", () => str(mb.slice(10, 5)));
        row("map duplicate", () {
            mb.position(3).mark();
            auto s = mb.duplicate();
            s.reset();
            return str(s) ~ " " ~ str(s.position());
        });
        row("map read only view", () => str(mb.asReadOnlyBuffer()));
        row("map char view", () { mb.position(0); return str(cast(int) mb.asCharBuffer().get(0)); });
        row("map alignment", () => str(mb.alignmentOffset(0, 8)) ~ " " ~ str(mb.alignmentOffset(5,
                16)) ~ " " ~ str(mb.alignmentOffset(1, 4096)));
    }

    void mapWrites()
    {
        row("map write", () { mw = ch.map(MapMode.READ_WRITE, 6, 5); return str(mw) ~ " " ~ text(mw); });
        row("map write alignment", () => str(mw.alignmentOffset(0, 8)) ~ " " ~ str(mw.alignmentOffset(2, 1024)));
        row("map write put", () { mw.put(of("WORLD")); return str(mw.position()) ~ " " ~ content(a); });
        row("map write seen by read only", () { mb.position(0); return text(mb); });
        row("map write force", () => str(mw.force() is mw));
        row("map write force range", () => str(mw.force(1, 3) is mw));
        row("map write force bad", () => str(mw.force(-1, 2)));
        row("map write force past", () => str(mw.force(3, 5)));
        row("map write load", () => str(mw.load().isLoaded()));
        row("map write compact", () {
            mw.position(2);
            mw.compact();
            return str(mw.position()) ~ " " ~ str(mw.limit()) ~ " " ~ content(a);
        });
        row("map write array", () => str(mw.array()));
        row("map write read only view", () {
            auto r = mw.asReadOnlyBuffer();
            return str(r) ~ " " ~ str(r.isReadOnly()) ~ " " ~ str(r.isDirect());
        });
    }

    void mapModes()
    {
        row("map private", () {
            auto p = ch.map(MapMode.PRIVATE, 0, 5);
            p.put(0, cast(byte) 'X');
            return str(p) ~ " " ~ cast(char) p.get(0) ~ " " ~ content(a);
        });
        row("map extend", () {
            auto e = ch.map(MapMode.READ_WRITE, 20, 4);
            e.put(of("tail"));
            return str(ch.size()) ~ " " ~ content(a)[20 .. $];
        });
        row("map read only extend writable", () {
            ch.map(MapMode.READ_ONLY, 30, 2);
            return str(ch.size());
        });
        row("map empty", () {
            auto e = ch.map(MapMode.READ_WRITE, 3, 0);
            return str(e) ~ " " ~ str(e.isLoaded()) ~ " " ~ str(e.force(5, 10) is e) ~ " " ~ str(e.load().isDirect());
        });
        row("map empty read only", () => str(ch.map(MapMode.READ_ONLY, 0, 0)));
        row("map negative position", () => str(ch.map(MapMode.READ_ONLY, -1, 1)));
        row("map negative size", () => str(ch.map(MapMode.READ_ONLY, 0, -1)));
        row("map overflow", () => str(ch.map(MapMode.READ_ONLY, long.max, 1)));
        row("map too big", () => str(ch.map(MapMode.READ_ONLY, 0, cast(long) int.max + 1)));
    }

    void mapChannels()
    {
        row("map read channel write", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            return str(c.map(MapMode.READ_WRITE, 0, 1));
        });
        row("map read channel private", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            return str(c.map(MapMode.PRIVATE, 0, 1));
        });
        row("map read channel extend", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            return str(c.map(MapMode.READ_ONLY, 0, 100));
        });
        row("map read channel", () {
            auto c = FileChannel.open(a);
            scope (exit)
                c.close();
            auto m = c.map(MapMode.READ_ONLY, 0, 5);
            return str(m) ~ " " ~ text(m);
        });
        row("map write channel", () {
            auto c = FileChannel.open(a, WRITE);
            scope (exit)
                c.close();
            return str(c.map(MapMode.READ_ONLY, 0, 1));
        });
        row("map raf", () {
            auto f = new RandomAccessFile(a.toString(), "rw");
            scope (exit)
                f.close();
            auto m = f.getChannel().map(MapMode.READ_WRITE, 0, 2);
            m.put(of("ok"));
            return str(m) ~ " " ~ content(a)[0 .. 2];
        });
        row("map fis", () {
            auto f = new FileInputStream(a.toString());
            scope (exit)
                f.close();
            auto m = f.getChannel().map(MapMode.READ_ONLY, 0, 2);
            return str(m) ~ " " ~ text(m);
        });
    }

    void mapEnds()
    {
        row("map closed", () { ch.close(); return str(ch.map(MapMode.READ_ONLY, 0, 1)); });
        row("map survives close", () { mw.clear(); return text(mw) ~ " " ~ str(mb.get(7)); });
        row("map mode names", () {
            const modes = [MapMode.READ_ONLY, MapMode.READ_WRITE, MapMode.PRIVATE];
            return modes[0].toString() ~ " " ~ modes[1].toString() ~ " " ~ modes[2].toString();
        });
        row("map null mode", () => str(ch.map(MapMode.init, 0, 1)));
    }
}

@("FileChannel.open and FileChannel.map match Temurin 21.0.13 step by step")
unittest
{
    import std.file : rmdirRecurse;

    Steps s;
    s.setUp();
    scope (exit)
        rmdirRecurse(s.dir);
    s.opens();
    s.openModes();
    s.openFiles();
    s.openLinks();
    s.maps();
    s.mapViews();
    s.mapWrites();
    s.mapModes();
    s.mapChannels();
    s.mapEnds();
    string[] expected;
    foreach (line; lineSplitter(import("file_channel_open_map.tsv")))
        expected ~= line;
    auto lines = s.lines;
    foreach (i, line; lines)
    {
        const golden = i < expected.length ? expected[i] : "";
        assert(line == golden, "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ golden ~ "`");
    }
    assert(lines.length == expected.length, lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
}

@("a mapping released by the collector leaves pinned views and other mappings intact")
unittest
{
    import core.memory : GC;
    import std.file : remove, tempDir, write;
    import std.path : buildPath;
    import std.process : thisProcessID;

    const file = buildPath(tempDir(), "flint-fcom-gc-" ~ thisProcessID.to!string);
    write(file, "0123456789");
    scope (exit)
        remove(file);
    auto ch = FileChannel.open(Path.of(file), READ, WRITE);
    scope (exit)
        ch.close();
    // Many unreachable mappings are released; a char view pins its mapping, so it stays readable.
    auto view = ch.map(MapMode.READ_ONLY, 0, 10).asCharBuffer();
    foreach (i; 0 .. 2000)
        cast(void) ch.map(MapMode.READ_WRITE, i % 10, 1).get(0);
    GC.collect();
    GC.minimize();
    assert(view.get(0) == 0x3031);
    auto kept = ch.map(MapMode.READ_WRITE, 2, 3);
    GC.collect();
    kept.put(0, cast(byte) 'X');
    assert(kept.get(0) == 'X' && view.get(1) == 0x5833);
}
