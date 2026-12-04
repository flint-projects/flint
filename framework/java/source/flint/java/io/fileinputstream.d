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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/FileInputStream.java
// Modified by the Flint authors: the natives (io_util.c, FileInputStream.c) call flint.os.file; no FileChannel, SecurityManager or Blocker.
module flint.java.io.fileinputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.closeable : Closeable;
import flint.java.io.file : File;

import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.io.filedescriptor : FileDescriptor;

@safe:

/++
Java's `FileInputStream`: reads the bytes of a file through its own descriptor, from the current position, until it
is closed. Opening, reading, skipping, `available` and closing follow the JDK's natives over `flint.os.file`
(`os.file.*` engine bindings), with Java's exception types and messages: a file that can't be opened is a
`FileNotFoundException` "`path` (`reason`)", a read after `close` an `IOException` "Stream Closed".

`getChannel` is not ported yet (FileChannel). A `null` array argument counts as empty (R26).
+/
@CanonicalName("flint.java.io.FileInputStream")
class FileInputStream : InputStream
{
    private enum int DEFAULT_BUFFER_SIZE = 8192;

    private FileDescriptor fd_;
    private string path_;
    private bool closed_;
    private Closeable channel_;

    /++
    Java's `FileInputStream(File file)`: open `file` for reading. Throws `NullPointerException` for a `null` file,
    `FileNotFoundException` "Invalid file path" for a path holding NUL, and `FileNotFoundException` naming the path
    and the reason when it is missing, a directory or unreadable.
    +/
    this(File file)
    {
        import flint.java.io.filedescriptor : openInto, throwNullFile;
        import flint.os.file : FileOpenMode;

        if (file is null)
            throwNullFile();
        const name = file.getPath();
        fd_ = new FileDescriptor;
        fd_.attach(this);
        path_ = name;
        openInto(fd_, name, FileOpenMode.read);
    }

    /// Java's `FileInputStream(String name)`: open the file `name` for reading.
    this(string name)
    {
        this(new File(name));
    }

    /// Java's `FileInputStream(FileDescriptor fdObj)`: read through an existing descriptor, which this stream shares
    /// with every other user of it. Throws `NullPointerException` for `null`.
    this(FileDescriptor fdObj)
    {
        import flint.java.io.filedescriptor : throwNullFile;

        if (fdObj is null)
            throwNullFile();
        fd_ = fdObj;
        fd_.attach(this);
    }

    /// The next byte as 0..255, or -1 at the end of the file.
    override int read()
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

    /// Read up to `b.length` bytes; the count read, or -1 at the end of the file.
    override int read(scope ubyte[] b)
    {
        return readBytes(b, 0, b.length > int.max ? int.max : cast(int) b.length);
    }

    /// Read up to `len` bytes into `b` from `off`; the count read, 0 when `len` is 0, or -1 at the end of the file.
    /// Throws `IndexOutOfBoundsException` for a range outside `b`.
    override int read(scope ubyte[] b, int off, int len)
    {
        return readBytes(b, off, len);
    }

    /// Every remaining byte, sized from the file's length when it has one.
    override ubyte[] readAllBytes()
    {
        const length = length0();
        const position = position0();
        const size = length - position;
        if (length <= 0 || size <= 0 || size > int.max)
            return super.readAllBytes();
        int capacity = cast(int) size;
        auto buf = new ubyte[capacity];
        int nread;
        int n;
        for (;;)
        {
            // Read to the end, which may be more or less than the length read first (a file truncated or grown).
            while ((n = read(buf, nread, capacity - nread)) > 0)
                nread += n;
            if (n < 0 || (n = read()) < 0)
                break;
            const grown = capacity + (capacity > 1 ? capacity : 1);
            capacity = grown > DEFAULT_BUFFER_SIZE ? grown : DEFAULT_BUFFER_SIZE;
            buf.length = capacity;
            buf[nread++] = cast(ubyte) n;
        }
        return capacity == nread ? buf : buf[0 .. nread];
    }

    /// Up to `len` bytes into a new array, fewer at the end of the file. Throws `IllegalArgumentException` "len < 0".
    override ubyte[] readNBytes(int len)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (len < 0)
            throw new IllegalArgumentException("len < 0");
        if (len == 0)
            return [];
        const length = length0();
        const position = position0();
        const size = length - position;
        if (length <= 0 || size <= 0)
            return super.readNBytes(len);
        const capacity = cast(int)(len < size ? len : size);
        auto buf = new ubyte[capacity];
        int remaining = capacity;
        int nread;
        int n;
        do
        {
            n = read(buf, nread, remaining);
            if (n > 0)
            {
                nread += n;
                remaining -= n;
            }
            else if (n == 0)
            {
                const b = cast(byte) read();
                if (b == -1)
                    break;
                buf[nread++] = cast(ubyte) b;
                remaining--;
            }
        }
        while (n >= 0 && remaining > 0);
        return capacity == nread ? buf : buf[0 .. nread];
    }

    /// Copy every remaining byte to `target`, returning the count. Java's FileChannel fast path for a
    /// `FileOutputStream` target is not ported; the bytes and the count are the same.
    override long transferTo(OutputStream target)
    {
        return super.transferTo(target);
    }

    /// Move the position by `n` bytes, even backwards or past the end, and return the distance moved. Throws
    /// `IOException` when the file can't seek (a pipe: "Illegal seek").
    override long skip(long n)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : skipFile;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = skipFile(fd, n);
        if (outcome.failed)
            throwLastError(outcome.error, "Seek error");
        return outcome.value;
    }

    /// An estimate of the bytes readable without blocking: the distance to the end of a regular file, the queued bytes
    /// of a pipe or device; clamped to 0..`int.max`.
    override int available()
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.os.file : fileAvailable;

        const fd = fd_.descriptor;
        if (fd == -1)
            throwStreamClosed();
        const outcome = fileAvailable(fd);
        if (outcome.failed)
            throwLastError(outcome.error, null);
        return outcome.value > int.max ? int.max : outcome.value < 0 ? 0 : cast(int) outcome.value;
    }

    /// Close the stream and its descriptor, with every other stream sharing the descriptor. Later calls do nothing.
    override void close()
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

    /// The descriptor this stream reads through.
    final FileDescriptor getFD() pure nothrow @nogc
    {
        return fd_;
    }

    // Java's readBytes native (io_util.c): bounds first, then a zero length, then the closed check.
    private int readBytes(scope ubyte[] b, int off, int len)
    {
        import flint.java.io.filedescriptor : throwLastError, throwStreamClosed;
        import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
        import flint.os.file : readFile;

        if (off < 0 || len < 0 || b.length - off < len || off > b.length)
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

    private long length0()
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

    private long position0()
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
}
