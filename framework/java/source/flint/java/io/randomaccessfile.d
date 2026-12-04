/*
 * Copyright (c) 1994, 2023, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/RandomAccessFile.java
// Modified by the Flint authors: the natives (io_util.c, RandomAccessFile.c) call flint.os.file; no FileChannel, SecurityManager, Blocker or O_TEMPORARY.
module flint.java.io.randomaccessfile;

import flint.java.io.datainput : DataInput;

import flint.java.io.dataoutput : DataOutput;

import flint.java.io.file : File;
import flint.java.io.closeable : Closeable;
import flint.java.io.filedescriptor : FileDescriptor;
import flint.java.io.outputstream : OutputStream;

@safe:

/++
Java's `RandomAccessFile`: reads and writes a file at a file pointer that `seek` moves, in mode "r", "rw", "rws"
or "rwd". The natives (open, read, write, file pointer, seek, length, `setLength`, close) follow the JDK's over
`flint.os.file` (`os.file.*` engine bindings), with Java's exception types and messages: "Negative seek offset",
"Stream Closed", `EOFException` from the `readFully` family, and the system's reason for a failed call.

`getChannel` is not ported yet (FileChannel). `readLine` returns `null` at the end of the file and maps each byte
to one UTF-16 code unit, as Java does; `writeBytes`, `writeChars` and `writeUTF` take the string's UTF-16 units. A
`null` array argument counts as empty (R26).
+/
class RandomAccessFile : DataOutput, DataInput, Closeable
{
    private FileDescriptor fd_;
    private bool rw_;
    private string path_;
    private bool closed_;
    private Closeable channel_;
    private ubyte[8] buffer_;

    /// Java's `RandomAccessFile(String name, String mode)`.
    this(string name, string mode)
    {
        this(new File(name), mode);
    }

    /++
    Java's `RandomAccessFile(File file, String mode)`: open `file` for reading ("r") or reading and writing ("rw",
    creating it; "rws" and "rwd" write synchronously). Throws `IllegalArgumentException` for another mode (checked
    first), `NullPointerException` for a `null` file, and `FileNotFoundException` for a path holding NUL ("Invalid
    file path") or a file that can't be opened ("`path` (`reason`)").
    +/
    this(File file, string mode)
    {
        import flint.java.io.filedescriptor : openInto, throwNullFile;
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;
        import flint.os.file : FileOpenMode;

        FileOpenMode openMode;
        bool valid = true;
        if (mode == "r")
            openMode = FileOpenMode.read;
        else if (mode.length >= 2 && mode[0 .. 2] == "rw")
        {
            rw_ = true;
            if (mode.length == 2)
                openMode = FileOpenMode.readWrite;
            else if (mode == "rws")
                openMode = FileOpenMode.readWriteSync;
            else if (mode == "rwd")
                openMode = FileOpenMode.readWriteDataSync;
            else
                valid = false;
        }
        else
            valid = false;
        if (!valid)
            throw new IllegalArgumentException(
                    "Illegal mode \"" ~ mode ~ "\" must be one of \"r\", \"rw\", \"rws\", or \"rwd\"");
        if (file is null)
            throwNullFile();
        const name = file.getPath();
        fd_ = new FileDescriptor;
        fd_.attach(this);
        path_ = name;
        openInto(fd_, name, openMode);
    }

    /++
    Flint-internal: the stream's `FileChannel` (the `getChannel` of `flint.java.nio.channels.filechannel`, which
    `flint:java` can't depend on), created once by `create` and closed with the stream. `closed` says whether the
    stream was already closed when the channel was made, so the caller closes the new channel at once, as Java does.
    +/
    package(flint.java) Closeable channel(scope Closeable delegate() @safe create, out bool closed)
    {
        synchronized (this)
        {
            if (channel_ is null)
                channel_ = create();
            closed = closed_;
            return channel_;
        }
    }

    private Closeable attachedChannel()
    {
        synchronized (this)
            return channel_;
    }

    /// Flint-internal: whether the file was opened for writing ("rw", "rws" or "rwd"), as `FileChannelImpl` asks.
    package(flint.java) bool writableMode() const pure nothrow @nogc
    {
        return rw_;
    }

    /// The descriptor of the open file.
    final FileDescriptor getFD() pure nothrow @nogc
    {
        return fd_;
    }

    /// The next byte as 0..255, or -1 at the end of the file.
    int read()
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : readFile;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        ubyte[1] one;
        const outcome = readFile(fd, one[]);
        if (outcome.failed)
            throwLastError(outcome.error, "Read error");
        return outcome.value == 0 ? -1 : one[0];
    }

    /// Read up to `len` bytes into `b` from `off`; the count, 0 when `len` is 0, or -1 at the end of the file.
    int read(scope ubyte[] b, int off, int len)
    {
        return readBytes(b, off, len);
    }

    /// Read up to `b.length` bytes; the count, or -1 at the end of the file.
    int read(scope ubyte[] b)
    {
        return readBytes(b, 0, b.length > int.max ? int.max : cast(int) b.length);
    }

    /// Fill `b`, or throw `EOFException` at the end of the file.
    final void readFully(scope ubyte[] b)
    {
        readFully(b, 0, b.length > int.max ? int.max : cast(int) b.length);
    }

    /// Read exactly `len` bytes into `b` from `off`, or throw `EOFException` at the end of the file.
    final void readFully(scope ubyte[] b, int off, int len)
    {
        import flint.java.io.eofexception : EOFException;

        int n;
        do
        {
            const count = read(b, off + n, len - n);
            if (count < 0)
                throw new EOFException;
            n += count;
        }
        while (n < len);
    }

    /// Move the file pointer forward by up to `n` bytes, never past the end; the count skipped.
    int skipBytes(int n)
    {
        if (n <= 0)
            return 0;
        const pos = getFilePointer();
        const len = length();
        long newpos = pos + n;
        if (newpos > len)
            newpos = len;
        seek(newpos);
        return cast(int)(newpos - pos);
    }

    /// Write the low eight bits of `b` at the file pointer.
    void write(int b)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : writeFile;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const ubyte[1] one = [cast(ubyte) b];
        const outcome = writeFile(fd, one[]);
        if (outcome.failed)
            throwLastError(outcome.error, "Write error");
    }

    /// Write every byte of `b` at the file pointer.
    void write(scope const(ubyte)[] b)
    {
        writeBytes(b, 0, b.length > int.max ? int.max : cast(int) b.length);
    }

    /// Write `len` bytes of `b` from `off` at the file pointer.
    void write(scope const(ubyte)[] b, int off, int len)
    {
        writeBytes(b, off, len);
    }

    /// The file pointer: the offset of the next read or write.
    long getFilePointer()
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : filePosition;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = filePosition(fd);
        if (outcome.failed)
            throwLastError(outcome.error, "Seek failed");
        return outcome.value;
    }

    /// Move the file pointer to `pos`, which may be past the end. Throws `IOException` "Negative seek offset".
    void seek(long pos)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : seekFile;

        if (pos < 0)
            throw new IOException("Negative seek offset");
        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = seekFile(fd, pos);
        if (outcome.failed)
            throwLastError(outcome.error, "Seek failed");
    }

    /// The file's length in bytes.
    long length()
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : fileLength;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = fileLength(fd);
        if (outcome.failed)
            throwLastError(outcome.error, "GetLength failed");
        return outcome.value;
    }

    /// Truncate or extend the file to `newLength`; a file pointer beyond the new end moves to it.
    void setLength(long newLength)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : setFileLength;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = setFileLength(fd, newLength);
        if (outcome.failed)
            throwLastError(outcome.error, "setLength failed");
    }

    /// Close the file and its descriptor, with every stream sharing the descriptor. Later calls do nothing.
    void close()
    {
        synchronized (this)
        {
            if (closed_)
                return;
            closed_ = true;
        }
        if (auto channel = attachedChannel())
            channel.close();
        fd_.closeAll(() => fd_.close());
    }

    /// Read one byte as a boolean (nonzero is true).
    final bool readBoolean()
    {
        return readUnsignedByte() != 0;
    }

    /// Read a signed byte.
    final byte readByte()
    {
        return cast(byte) readUnsignedByte();
    }

    /// Read an unsigned byte, or throw `EOFException` at the end of the file.
    final int readUnsignedByte()
    {
        import flint.java.io.eofexception : EOFException;

        const ch = read();
        if (ch < 0)
            throw new EOFException;
        return ch;
    }

    /// Read a big-endian signed short.
    final short readShort()
    {
        return cast(short) readUnsignedShort();
    }

    /// Read a big-endian unsigned short.
    final int readUnsignedShort()
    {
        readFully(buffer_[], 0, 2);
        return (buffer_[1] & 0xff) + ((buffer_[0] & 0xff) << 8);
    }

    /// Read a big-endian UTF-16 code unit.
    final wchar readChar()
    {
        return cast(wchar) readUnsignedShort();
    }

    /// Read a big-endian int.
    final int readInt()
    {
        readFully(buffer_[], 0, 4);
        return readIntBits(buffer_[], 0);
    }

    /// Read a big-endian long.
    final long readLong()
    {
        readFully(buffer_[], 0, 8);
        return readLongBits(buffer_[], 0);
    }

    /// Read a big-endian float.
    final float readFloat()
    {
        readFully(buffer_[], 0, 4);
        union Bits
        {
            int i;
            float f;
        }

        Bits bits;
        bits.i = readIntBits(buffer_[], 0);
        return bits.f;
    }

    /// Read a big-endian double.
    final double readDouble()
    {
        readFully(buffer_[], 0, 8);
        union Bits
        {
            long l;
            double d;
        }

        Bits bits;
        bits.l = readLongBits(buffer_[], 0);
        return bits.d;
    }

    /// Read a line ended by "\n", "\r" or "\r\n", each byte one UTF-16 code unit; `null` at the end of the file.
    final string readLine()
    {
        ubyte[] input;
        int c = -1;
        bool eol;
        while (!eol)
        {
            switch (c = read())
            {
            case -1:
            case '\n':
                eol = true;
                break;
            case '\r':
                eol = true;
                const cur = getFilePointer();
                if (read() != '\n')
                    seek(cur);
                break;
            default:
                input ~= cast(ubyte) c;
                break;
            }
        }
        if (c == -1 && input.length == 0)
            return null;
        return latin1(input);
    }

    /// Read a string in modified UTF-8 with a two-byte length prefix, as `DataInputStream.readUTF`.
    final string readUTF()
    {
        import flint.java.io.datainputstream : DataInputStream;

        return DataInputStream.readUTF(this);
    }

    /// Write a boolean as one byte.
    final void writeBoolean(bool v)
    {
        write(v ? 1 : 0);
    }

    /// Write the low eight bits of `v`.
    final void writeByte(int v)
    {
        write(v);
    }

    /// Write the low sixteen bits of `v`, high byte first.
    final void writeShort(int v)
    {
        buffer_[1] = cast(ubyte) v;
        buffer_[0] = cast(ubyte)(v >>> 8);
        write(buffer_[], 0, 2);
    }

    /// Write a UTF-16 code unit, high byte first.
    final void writeChar(int v)
    {
        writeShort(v);
    }

    /// Write an int, high byte first.
    final void writeInt(int v)
    {
        putInt(buffer_[], 0, v);
        write(buffer_[], 0, 4);
    }

    /// Write a long, high byte first.
    final void writeLong(long v)
    {
        putLong(buffer_[], 0, v);
        write(buffer_[], 0, 8);
    }

    /// Write a float's `floatToIntBits`, high byte first.
    final void writeFloat(float v)
    {
        writeInt(javaFloatBits(v));
    }

    /// Write a double's `doubleToLongBits`, high byte first.
    final void writeDouble(double v)
    {
        writeLong(javaDoubleBits(v));
    }

    /// Write the low eight bits of each UTF-16 code unit of `s`, in one write.
    final void writeBytes(scope const(char)[] s)
    {
        ubyte[] b;
        foreach (unit; Units(s))
            b ~= cast(ubyte) unit;
        writeBytes(b, 0, cast(int) b.length);
    }

    /// Write each UTF-16 code unit of `s` as two bytes, high byte first, in one write.
    final void writeChars(scope const(char)[] s)
    {
        ubyte[] b;
        foreach (unit; Units(s))
        {
            b ~= cast(ubyte)(unit >>> 8);
            b ~= cast(ubyte) unit;
        }
        writeBytes(b, 0, cast(int) b.length);
    }

    /// Write `s` in modified UTF-8 with a two-byte length prefix, in one write. Throws `UTFDataFormatException` when
    /// the encoding exceeds 65535 bytes.
    final void writeUTF(scope const(char)[] s)
    {
        import flint.java.io.dataoutputstream : DataOutputStream;

        new DataOutputStream(new Sink(this)).writeUTF(s);
    }

    // Java's readBytes native (io_util.c): bounds first, then a zero length, then the closed check.
    private int readBytes(scope ubyte[] b, int off, int len)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
        import flint.os.file : readFile;

        if (off < 0 || len < 0 || cast(size_t) off > b.length || cast(size_t) len > b.length - off)
            throw new IndexOutOfBoundsException;
        if (len == 0)
            return 0;
        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = readFile(fd, b[off .. off + len]);
        if (outcome.failed)
            throwLastError(outcome.error, "Read error");
        return outcome.value == 0 ? -1 : cast(int) outcome.value;
    }

    // Java's writeBytes native (io_util.c): bounds first, then a zero length, then the closed check.
    private void writeBytes(scope const(ubyte)[] b, int off, int len)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
        import flint.os.file : writeFile;

        if (off < 0 || len < 0 || cast(size_t) off > b.length || cast(size_t) len > b.length - off)
            throw new IndexOutOfBoundsException;
        if (len == 0)
            return;
        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = writeFile(fd, b[off .. off + len]);
        if (outcome.failed)
            throwLastError(outcome.error, "Write error");
    }
}

// The OutputStream `writeUTF` hands its one encoded write to.
private final class Sink : OutputStream
{
    private RandomAccessFile file_;

    this(RandomAccessFile file) pure nothrow @nogc
    {
        file_ = file;
    }

    override void write(int b)
    {
        file_.write(b);
    }

    override void write(scope const(ubyte)[] b, int off, int len)
    {
        file_.write(b, off, len);
    }
}

// The UTF-16 code units of UTF-8 text, as Java's String holds them.
private struct Units
{
    const(char)[] text;

    int opApply(scope int delegate(wchar) @safe dg) scope
    {
        size_t index;
        while (index < text.length)
        {
            const c = nextCodePoint(text, index);
            int result;
            if (c > 0xFFFF)
            {
                const v = c - 0x10000;
                result = dg(cast(wchar)(0xD800 + (v >> 10)));
                if (result == 0)
                    result = dg(cast(wchar)(0xDC00 + (v & 0x3FF)));
            }
            else
                result = dg(cast(wchar) c);
            if (result != 0)
                return result;
        }
        return 0;
    }
}

// Bytes as Latin-1 code units, in UTF-8.
private string latin1(scope const(ubyte)[] bytes) pure nothrow
{
    char[] result;
    foreach (b; bytes)
    {
        if (b < 0x80)
            result ~= cast(char) b;
        else
        {
            result ~= cast(char)(0xC0 | (b >> 6));
            result ~= cast(char)(0x80 | (b & 0x3F));
        }
    }
    return result.idup;
}

private int readIntBits(scope const(ubyte)[] buffer, int offset) pure nothrow @nogc
{
    return (cast(int) buffer[offset] << 24) | (cast(int) buffer[offset + 1] << 16) | (
            cast(int) buffer[offset + 2] << 8) | cast(int) buffer[offset + 3];
}

private long readLongBits(scope const(ubyte)[] buffer, int offset) pure nothrow @nogc
{
    return (cast(long) readIntBits(buffer, offset) << 32) | (cast(long) readIntBits(buffer, offset + 4) & 0xFFFF_FFFFL);
}

private void putInt(scope ubyte[] buffer, int offset, int value) pure nothrow @nogc
{
    foreach (i; 0 .. 4)
        buffer[offset + i] = cast(ubyte)(value >>> (24 - 8 * i));
}

private void putLong(scope ubyte[] buffer, int offset, long value) pure nothrow @nogc
{
    putInt(buffer, offset, cast(int)(value >>> 32));
    putInt(buffer, offset + 4, cast(int) value);
}

// Java's floatToIntBits: every NaN is the canonical 0x7FC00000.
private int javaFloatBits(float value) pure nothrow @nogc
{
    if (value != value)
        return 0x7FC0_0000;
    union Bits
    {
        float f;
        int i;
    }

    Bits bits;
    bits.f = value;
    return bits.i;
}

// Java's doubleToLongBits: every NaN is the canonical 0x7FF8000000000000.
private long javaDoubleBits(double value) pure nothrow @nogc
{
    if (value != value)
        return 0x7FF8_0000_0000_0000L;
    union Bits
    {
        double d;
        long l;
    }

    Bits bits;
    bits.d = value;
    return bits.l;
}

private dchar nextCodePoint(scope const(char)[] text, ref size_t index) pure nothrow @nogc
{
    import flint.engine.aot.text : decodeUtf8;

    return decodeUtf8(text, index);
}
