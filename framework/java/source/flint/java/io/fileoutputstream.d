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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/FileOutputStream.java
// Modified by the Flint authors: the natives (io_util.c, FileOutputStream_md.c) call flint.os.file; no FileChannel, SecurityManager or Blocker.
module flint.java.io.fileoutputstream;

import flint.java.io.closeable : Closeable;
import flint.java.io.file : File;

import flint.java.io.outputstream : OutputStream;
import flint.java.io.filedescriptor : FileDescriptor;

@safe:

/++
Java's `FileOutputStream`: writes bytes to a file through its own descriptor until it is closed. The file is created
when missing and truncated, or appended to. Opening, writing and closing follow the JDK's natives over
`flint.os.file` (`os.file.*` engine bindings), with Java's exception types and messages: a file that can't be opened
is a `FileNotFoundException` "`path` (`reason`)", a write after `close` an `IOException` "Stream Closed".

`getChannel` is not ported yet (FileChannel). A `null` array argument counts as empty (R26).
+/
class FileOutputStream : OutputStream
{
    private FileDescriptor fd_;
    private string path_;
    private bool closed_;
    private Closeable channel_;

    /// Java's `FileOutputStream(String name)`: create or truncate the file `name`.
    this(string name)
    {
        this(new File(name), false);
    }

    /// Java's `FileOutputStream(String name, boolean append)`: write at the end of `name` when `append`.
    this(string name, bool append)
    {
        this(new File(name), append);
    }

    /// Java's `FileOutputStream(File file)`: create or truncate `file`.
    this(File file)
    {
        this(file, false);
    }

    /++
    Java's `FileOutputStream(File file, boolean append)`. Throws `NullPointerException` for a `null` file,
    `FileNotFoundException` "Invalid file path" for a path holding NUL, and `FileNotFoundException` naming the path
    and the reason when it is a directory or can't be created or opened.
    +/
    this(File file, bool append)
    {
        import flint.java.io.filedescriptor : openInto, throwNullFile;
        import flint.os.file : FileOpenMode;

        if (file is null)
            throwNullFile();
        const name = file.getPath();
        fd_ = new FileDescriptor;
        fd_.attach(this);
        path_ = name;
        openInto(fd_, name, append ? FileOpenMode.append : FileOpenMode.write);
    }

    /// Java's `FileOutputStream(FileDescriptor fdObj)`: write through an existing descriptor, shared with every other
    /// user of it. Throws `NullPointerException` for `null`.
    this(FileDescriptor fdObj)
    {
        import flint.java.io.filedescriptor : throwNullFile;

        if (fdObj is null)
            throwNullFile();
        fd_ = fdObj;
        fd_.attach(this);
    }

    /// Write the low eight bits of `b`.
    override void write(int b)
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

    /// Write every byte of `b`.
    override void write(scope const(ubyte)[] b)
    {
        for (; b.length > int.max; b = b[int.max .. $])
            writeBytes(b, 0, int.max);
        writeBytes(b, 0, cast(int) b.length);
    }

    /// Write `len` bytes of `b` from `off`. Throws `IndexOutOfBoundsException` for a range outside `b`.
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        writeBytes(b, off, len);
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

    /// The descriptor this stream writes through.
    final FileDescriptor getFD() pure nothrow @nogc
    {
        return fd_;
    }

    // Java's writeBytes native (io_util.c): bounds first, then a zero length, then the closed check per write.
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
