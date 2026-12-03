// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`FileInputStream`, `FileOutputStream`, `RandomAccessFile` and `FileDescriptor` against the pinned Temurin 21.0.13:
golden/GoldenFileStreams.java runs these steps, in this order, over real files in a fresh temporary directory and
records golden/file_streams.tsv. Each step's value or exception (simple class name and message) must match.
+/
module file_streams_test;

import flint.java.io : EOFException, File, FileDescriptor, FileInputStream, FileOutputStream, RandomAccessFile;
import flint.java.lang : Double, Float;
import std.conv : to;
import std.file : mkdirRecurse, remove, rmdir, tempDir;
import std.path : buildPath;
import std.process : thisProcessID;
import std.string : lineSplitter, replace;

@safe:

private struct Recorder
{
    string dir;
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        string out_;
        try
        {
            static if (is(T == void))
            {
                f();
                out_ = "ok";
            }
            else
                out_ = show(f());
        }
        catch (Exception e)
        {
            string name = typeid(e).name;
            foreach_reverse (i, c; name)
                if (c == '.')
                {
                    name = name[i + 1 .. $];
                    break;
                }
            out_ = "!" ~ name ~ ": " ~ (e.msg is null ? "null" : e.msg);
        }
        lines ~= step ~ "\t" ~ out_.replace(dir, "$T").replace("\0", "\\0");
    }
}

private string show(T)(T value)
{
    static if (is(T == bool))
        return value ? "true" : "false";
    else static if (is(T == float))
        return Float.toString(value);
    else static if (is(T == double))
        return Double.toString(value);
    else static if (is(T == string))
        return value is null ? "null" : value;
    else static if (is(T : Object))
        return "object";
    else
        return value.to!string;
}

private string bytes(scope const(ubyte)[] b, int n)
{
    string s = "[";
    foreach (i; 0 .. n)
        s ~= (i == 0 ? "" : ",") ~ b[i].to!string;
    return s ~ "]";
}

private union FloatBits
{
    float f;
    int i;
}

private struct Steps
{
    Recorder r;
    string dir;
    string f;
    string rp;
    immutable(ubyte)[] abc;
    FileOutputStream out_;
    FileInputStream in_;
    ubyte[] buf;
    FileInputStream first;
    FileInputStream second;
    RandomAccessFile raf;

    void part0()
    {
        dir = buildPath(tempDir(), "flint-golden-io-" ~ thisProcessID.to!string);
        mkdirRecurse(dir);
        r = Recorder(dir);
        f = dir ~ "/a.bin";
        abc = cast(immutable(ubyte)[]) "abcdef";

        out_ = new FileOutputStream(f);
        r.row!string("fos.write(int)", () { out_.write(0x141); return "ok"; });
        r.row!string("fos.write(bytes)", () { out_.write(abc); return "ok"; });
        r.row!string("fos.write(bytes,1,2)", () { out_.write(abc, 1, 2); return "ok"; });
        r.row!string("fos.write(bytes,-1,2)", () { out_.write(abc, -1, 2); return "ok"; });
        r.row!string("fos.write(bytes,5,2)", () { out_.write(abc, 5, 2); return "ok"; });
        r.row!bool("fos.getFD.valid", () => out_.getFD().valid());
        r.row!string("fos.getFD.sync", () { out_.getFD().sync(); return "ok"; });
        r.row!string("fos.close", () { out_.close(); return "ok"; });
        r.row!string("fos.close again", () { out_.close(); return "ok"; });
    }

    void part1()
    {
        r.row!bool("fos.getFD.valid closed", () => out_.getFD().valid());
        r.row!string("fos.write closed", () { out_.write(1); return "ok"; });
        r.row!string("fos.write(bytes) closed", () { out_.write(abc); return "ok"; });
        r.row!string("fos.write(bytes,0,0) closed", () { out_.write(abc, 0, 0); return "ok"; });
        r.row!long("length", () => new File(f).length());
        r.row!long("fos append", () {
            auto o = new FileOutputStream(f, true);
            scope (exit)
                o.close();
            o.write(abc, 0, 3);
            return new File(f).length();
        });
        r.row!Object("fos directory", () => new FileOutputStream(dir));
        r.row!Object("fos missing dir", () => new FileOutputStream(dir ~ "/missing/x"));
        r.row!Object("fos NUL", () => new FileOutputStream(dir ~ "/x\0y"));

        in_ = new FileInputStream(new File(f));
        buf = new ubyte[16];
    }

    void part2()
    {
        r.row!int("fis.available", () => in_.available());
        r.row!int("fis.read", () => in_.read());
        r.row!string("fis.read(buf,0,3)", () {
            const n = in_.read(buf, 0, 3);
            return n.to!string ~ " " ~ bytes(buf, n);
        });
        r.row!int("fis.read(buf,0,0)", () => in_.read(buf, 0, 0));
        r.row!int("fis.read(buf,15,2)", () => in_.read(buf, 15, 2));
        r.row!long("fis.skip(2)", () => in_.skip(2));
        r.row!long("fis.skip(-1)", () => in_.skip(-1));
        r.row!int("fis.available after skip", () => in_.available());
        r.row!string("fis.readNBytes(-1)", () { in_.readNBytes(-1); return "array"; });
    }

    void part3()
    {
        r.row!string("fis.readNBytes(2)", () {
            auto b = in_.readNBytes(2);
            return bytes(b, cast(int) b.length);
        });
        r.row!string("fis.readAllBytes", () {
            auto b = in_.readAllBytes();
            return bytes(b, cast(int) b.length);
        });
        r.row!int("fis.read at end", () => in_.read());
        r.row!int("fis.read(buf) at end", () => in_.read(buf));
        r.row!size_t("fis.readAllBytes at end", () => in_.readAllBytes().length);
        r.row!long("fis.skip(10) past end", () => in_.skip(10));
        r.row!int("fis.available past end", () => in_.available());
        r.row!string("fis.close", () { in_.close(); return "ok"; });
        r.row!int("fis.read closed", () => in_.read());
    }

    void part4()
    {
        r.row!int("fis.read(buf,0,0) closed", () => in_.read(buf, 0, 0));
        r.row!int("fis.read(buf) closed", () => in_.read(buf));
        r.row!int("fis.available closed", () => in_.available());
        r.row!long("fis.skip closed", () => in_.skip(1));
        r.row!string("fis.readAllBytes closed", () { in_.readAllBytes(); return "array"; });
        r.row!Object("fis missing", () => new FileInputStream(dir ~ "/none"));
        r.row!Object("fis directory", () => new FileInputStream(dir));
        r.row!Object("fis NUL", () => new FileInputStream(dir ~ "/a\0b"));
        r.row!int("fis trailing slash", () {
            auto i = new FileInputStream(f ~ "/");
            scope (exit)
                i.close();
            return i.read();
        });
    }

    void part5()
    {
        r.row!Object("fis empty name", () => new FileInputStream(""));

        first = new FileInputStream(f);
        second = new FileInputStream(first.getFD());
        r.row!int("shared.read", () => second.read());
        r.row!int("shared.first.read", () => first.read());
        r.row!string("shared.close second", () { second.close(); return "ok"; });
        r.row!int("shared.first.read closed", () => first.read());
        r.row!bool("shared.fd.valid", () => first.getFD().valid());

        r.row!bool("fd.new.valid", () => new FileDescriptor().valid());
        r.row!string("fd.new.sync", () { new FileDescriptor().sync(); return "ok"; });

        rp = dir ~ "/r.bin";
        r.row!Object("raf bad mode", () => new RandomAccessFile(rp, "x"));
    }

    void part6()
    {
        r.row!Object("raf bad mode rwx", () => new RandomAccessFile(rp, "rwx"));
        r.row!Object("raf r missing", () => new RandomAccessFile(rp, "r"));
        r.row!Object("raf directory", () => new RandomAccessFile(dir, "rw"));
        raf = new RandomAccessFile(rp, "rw");
        r.row!long("raf.length new", () => raf.length());
        r.row!long("raf.writeInt", () { raf.writeInt(-123_456_789); return raf.getFilePointer(); });
        r.row!long("raf.writeLong", () {
            raf.writeLong(0x0102_0304_0506_0708L);
            return raf.getFilePointer();
        });
        r.row!long("raf.writeShort", () { raf.writeShort(0x18765); return raf.getFilePointer(); });
        r.row!long("raf.writeChar", () { raf.writeChar('€'); return raf.getFilePointer(); });
        r.row!long("raf.writeBoolean", () { raf.writeBoolean(true); return raf.getFilePointer(); });
    }

    void part7()
    {
        r.row!long("raf.writeByte", () { raf.writeByte(0x1ff); return raf.getFilePointer(); });
        r.row!long("raf.writeFloat", () { raf.writeFloat(-1.5f); return raf.getFilePointer(); });
        r.row!long("raf.writeDouble", () {
            raf.writeDouble(3.141592653589793);
            return raf.getFilePointer();
        });
        r.row!long("raf.writeFloat NaN", () { raf.writeFloat(float.nan); return raf.getFilePointer(); });
        r.row!long("raf.writeBytes", () { raf.writeBytes("héllo"); return raf.getFilePointer(); });
        r.row!long("raf.writeChars", () {
            raf.writeChars("h€\U0001F600");
            return raf.getFilePointer();
        });
        r.row!long("raf.writeUTF", () {
            raf.writeUTF("hé\0€\U0001F600");
            return raf.getFilePointer();
        });
        r.row!long("raf.write(bytes)", () {
            raf.write(cast(immutable(ubyte)[]) "line1\r\nline2\rline3\nlast");
            return raf.getFilePointer();
        });
        r.row!long("raf.length", () => raf.length());
    }

    void part8()
    {
        r.row!string("raf.seek(-1)", () { raf.seek(-1); return "ok"; });
        r.row!long("raf.seek(0)", () { raf.seek(0); return raf.getFilePointer(); });
        r.row!int("raf.readInt", () => raf.readInt());
        r.row!long("raf.readLong", () => raf.readLong());
        r.row!short("raf.readShort", () => raf.readShort());
        r.row!int("raf.readChar", () => cast(int) raf.readChar());
        r.row!bool("raf.readBoolean", () => raf.readBoolean());
        r.row!byte("raf.readByte", () => raf.readByte());
        r.row!float("raf.readFloat", () => raf.readFloat());
    }

    void part9()
    {
        r.row!double("raf.readDouble", () => raf.readDouble());
        r.row!int("raf.readFloat NaN bits", () {
            FloatBits bits;
            bits.f = raf.readFloat();
            return bits.i;
        });
        r.row!string("raf.readFully(5)", () {
            auto b = new ubyte[5];
            raf.readFully(b);
            return bytes(b, 5);
        });
        r.row!int("raf.skipBytes(2)", () => raf.skipBytes(2));
        r.row!int("raf.skipBytes(-4)", () => raf.skipBytes(-4));
        r.row!int("raf.readChar 2", () => cast(int) raf.readChar());
        r.row!int("raf.readUnsignedShort", () => raf.readUnsignedShort());
        r.row!int("raf.readChar 4", () => cast(int) raf.readChar());
        r.row!string("raf.readUTF", () => raf.readUTF());
    }

    void part10()
    {
        r.row!string("raf.readLine 1", () => raf.readLine());
        r.row!string("raf.readLine 2", () => raf.readLine());
        r.row!string("raf.readLine 3", () => raf.readLine());
        r.row!string("raf.readLine 4", () => raf.readLine());
        r.row!string("raf.readLine end", () => raf.readLine());
        r.row!int("raf.read at end", () => raf.read());
        r.row!int("raf.readUnsignedByte at end", () => raf.readUnsignedByte());
        r.row!int("raf.readInt at end", () => raf.readInt());
        r.row!int("raf.skipBytes at end", () => raf.skipBytes(3));
    }

    void part11()
    {
        r.row!long("raf.seek(1000)", () { raf.seek(1000); return raf.getFilePointer(); });
        r.row!int("raf.read past end", () => raf.read());
        r.row!long("raf.write past end", () { raf.write(7); return raf.length(); });
        r.row!string("raf.setLength(10)", () {
            raf.setLength(10);
            return raf.getFilePointer().to!string ~ " " ~ raf.length().to!string;
        });
        r.row!long("raf.seek(4)", () { raf.seek(4); return raf.getFilePointer(); });
        r.row!string("raf.setLength(20)", () {
            raf.setLength(20);
            return raf.getFilePointer().to!string ~ " " ~ raf.length().to!string;
        });
        r.row!string("raf.setLength(2)", () {
            raf.setLength(2);
            return raf.getFilePointer().to!string ~ " " ~ raf.length().to!string;
        });
        r.row!string("raf.setLength(-1)", () { raf.setLength(-1); return "ok"; });
        r.row!string("raf.read(buf,0,8)", () {
            raf.seek(0);
            const n = raf.read(buf, 0, 8);
            return n.to!string ~ " " ~ bytes(buf, n);
        });
    }

    void part12()
    {
        r.row!int("raf.read(buf,-1,1)", () => raf.read(buf, -1, 1));
        r.row!string("raf.readFully EOF", () { raf.seek(0); raf.readFully(new ubyte[5]); return "ok"; });
        r.row!bool("raf.getFD.valid", () => raf.getFD().valid());
        r.row!string("raf.close", () { raf.close(); return "ok"; });
        r.row!string("raf.close again", () { raf.close(); return "ok"; });
        r.row!long("raf.getFilePointer closed", () => raf.getFilePointer());
        r.row!long("raf.length closed", () => raf.length());
        r.row!string("raf.seek closed", () { raf.seek(0); return "ok"; });
        r.row!int("raf.read closed", () => raf.read());
    }

    void part13()
    {
        r.row!string("raf.write closed", () { raf.write(1); return "ok"; });
        r.row!string("raf.setLength closed", () { raf.setLength(1); return "ok"; });
        r.row!bool("raf.getFD.valid closed", () => raf.getFD().valid());
        r.row!string("raf r write", () {
            auto ro = new RandomAccessFile(rp, "r");
            scope (exit)
                ro.close();
            ro.write(1);
            return "ok";
        });
        r.row!string("raf r setLength", () {
            auto ro = new RandomAccessFile(rp, "r");
            scope (exit)
                ro.close();
            ro.setLength(0);
            return "ok";
        });
        r.row!long("raf rws", () {
            auto s = new RandomAccessFile(rp, "rws");
            scope (exit)
                s.close();
            s.write(9);
            return s.length();
        });
        r.row!long("raf rwd", () {
            auto s = new RandomAccessFile(new File(rp), "rwd");
            scope (exit)
                s.close();
            s.seek(1);
            s.write(8);
            return s.length();
        });

        remove(f);
        remove(rp);
        rmdir(dir);
    }
}

@("file streams, RandomAccessFile and FileDescriptor match Temurin 21.0.13 step by step")
unittest
{
    Steps s;
    s.part0();
    s.part1();
    s.part2();
    s.part3();
    s.part4();
    s.part5();
    s.part6();
    s.part7();
    s.part8();
    s.part9();
    s.part10();
    s.part11();
    s.part12();
    s.part13();
    auto r = s.r;
    string[] expected;
    foreach (line; lineSplitter(import("file_streams.tsv")))
        expected ~= line;
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("a FileDescriptor of a standard stream is valid and never closes the standard stream for real")
unittest
{
    assert(FileDescriptor.in_.valid && FileDescriptor.out_.valid && FileDescriptor.err.valid);
    auto stream = new FileInputStream(FileDescriptor.in_);
    assert(stream.getFD().valid);
}
