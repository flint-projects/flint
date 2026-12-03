/*
 * Copyright (c) 2003, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/FileDescriptor.java
// Modified by the Flint authors: the descriptor is an int over flint.os.file; the standard descriptors are per-call objects; no handle, cleanup or SharedSecrets access.
module flint.java.io.filedescriptor;

import flint.java.io.closeable : Closeable;

@safe:

/++
Java's `FileDescriptor`: the handle of an open file, a standard stream, or nothing. The streams and
`RandomAccessFile` that share one close it together (`closeAll`).

Adapted from Java (R24 and AGENTS.md's rule against module-level mutable state): `in_`, `out_` and `err` (R19) are
static functions that return a descriptor of the standard input, output or error stream, a new object on each call,
not one shared instance. A stream that closes one of them redirects that standard stream to /dev/null, as Java
does, but the other objects still report `valid()`. A descriptor a file stream opened from a path closes its file
when the collector finalizes it, as Java's `FileCleanable` does; one built over a standard stream never does.
+/
// port:generated port-skeleton/1 openjdk@21.0.13 java.io.FileDescriptor sha256:830e4dce971c6ef2e4274b309ac79706e46e918b79f508744e94dc731e0dddec
/// Instances of the file descriptor class serve as an opaque handle to the underlying machine-specific structure
/// representing an open file, an open socket, or another source or sink of bytes. The main practical use for a file
/// descriptor is to create a `FileInputStream` or `FileOutputStream` to contain it. Applications should not create
/// their own file descriptors.
final class FileDescriptor
{
    // port:hand java.io.FileDescriptor
    private int fd_ = -1;
    private bool append_;
    private bool owned_;
    private bool closed_;
    private Closeable parent_;
    private Closeable[] otherParents_;

    /// Java's `FileDescriptor()`: an invalid descriptor, open on nothing.
    this() pure nothrow @nogc
    {
    }

    private this(int fd) pure nothrow @nogc
    {
        fd_ = fd;
    }

    /// A descriptor of the standard input stream (Java's `FileDescriptor.in`, R19).
    static FileDescriptor in_() pure nothrow
    {
        return new FileDescriptor(0);
    }

    /// A descriptor of the standard output stream (Java's `FileDescriptor.out`, R19).
    static FileDescriptor out_() pure nothrow
    {
        return new FileDescriptor(1);
    }

    /// A descriptor of the standard error stream (Java's `FileDescriptor.err`).
    static FileDescriptor err() pure nothrow
    {
        return new FileDescriptor(2);
    }

    /// Whether this descriptor names an open file, socket or other I/O resource.
    bool valid() const pure nothrow @nogc
    {
        return fd_ != -1;
    }

    /// Force every buffered change of the file to the device. Throws `SyncFailedException` ("sync failed") when it
    /// can't, including when the descriptor is not valid.
    void sync()
    {
        import flint.java.io.syncfailedexception : SyncFailedException;
        import flint.os.file : syncFile;

        if (syncFile(fd_).failed)
            throw new SyncFailedException("sync failed");
    }

    /// Flint-internal: the native descriptor, -1 once closed (Java's `JavaIOFileDescriptorAccess.get`).
    package(flint.java) int descriptor() const pure nothrow @nogc
    {
        return fd_;
    }

    /// Flint-internal: whether writes append (`JavaIOFileDescriptorAccess.getAppend`).
    package(flint.java) bool appending() const pure nothrow @nogc
    {
        return append_;
    }

    /// Flint-internal: a descriptor that owns `fd`, closed with its streams or when the collector finalizes it (a
    /// child process's pipe end, as Java's `ProcessImpl` wraps it).
    package(flint.java) static FileDescriptor adopt()(int fd) pure nothrow
    {
        auto descriptor = new FileDescriptor(fd);
        descriptor.owned_ = true;
        return descriptor;
    }

    /// Flint-internal: take ownership of a descriptor a file stream opened (`fileOpen` and `FileCleanable.register`).
    package(flint.java.io) void open(int fd, bool append) pure nothrow @nogc
    {
        fd_ = fd;
        append_ = append;
        owned_ = true;
    }

    /// Java's `attach`: record a stream or file that shares this descriptor, so `closeAll` closes it too.
    package(flint.java.io) void attach(Closeable c)
    {
        synchronized (this)
        {
            if (parent_ is null)
                parent_ = c;
            else if (otherParents_.length == 0)
                otherParents_ = [parent_, c];
            else
                otherParents_ ~= c;
        }
    }

    /++
    Java's `closeAll`: once, close every other stream sharing this descriptor, then run `release`, which closes the
    descriptor. The first failure is thrown, with the later ones suppressed; a failure of `release` comes first.
    +/
    package(flint.java.io) void closeAll(scope void delegate() @safe release)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.throwable : addSuppressed;

        synchronized (this)
        {
            if (closed_)
                return;
            closed_ = true;
            IOException failure;
            foreach (referent; otherParents_)
            {
                try
                    referent.close();
                catch (IOException x)
                {
                    if (failure is null)
                        failure = x;
                    else
                        failure.addSuppressed(x);
                }
            }
            try
                release();
            catch (IOException x)
            {
                if (failure !is null)
                    x.addSuppressed(failure);
                failure = x;
            }
            if (failure !is null)
                throw failure;
        }
    }

    /++
    Java's `close` (`fileDescriptorClose`): mark the descriptor invalid, then close it; a standard stream is
    redirected to /dev/null instead. Throws `IOException` with the system's reason when the close fails.
    +/
    package(flint.java.io) void close()
    {
        import flint.os.file : closeFile;

        int fd;
        synchronized (this)
        {
            fd = fd_;
            if (fd == -1)
                return;
            fd_ = -1;
            owned_ = false;
        }
        const outcome = closeFile(fd);
        if (outcome.failed)
            throwLastError(outcome.error, "close failed");
    }

    /// Java's `FileCleanable`: an owned descriptor still open when the collector finalizes this object is closed.
    ~this() nothrow @nogc
    {
        import flint.os.file : closeFile;

        if (owned_ && fd_ > 2)
            closeFile(fd_);
    }
    // port:end-hand

    // port:pending java.io.FileDescriptor#close0(): a native method

    // port:pending java.io.FileDescriptor#getAppend(int): a native method

    // port:pending java.io.FileDescriptor#getHandle(int): a native method

    // port:pending java.io.FileDescriptor#initIDs(): a native method

    // port:pending java.io.FileDescriptor#registerCleanup(PhantomCleanable): type PhantomCleanable does not resolve to a pinned type

    // port:pending java.io.FileDescriptor#set(int): the body is not written yet (--strip-pending)

    // port:pending java.io.FileDescriptor#setHandle(long): the body is not written yet (--strip-pending)

    // port:pending java.io.FileDescriptor#sync0(): a native method

    // port:pending java.io.FileDescriptor#unregisterCleanup(): the body is not written yet (--strip-pending)
}
// port:end

/++
Throw Java's `IOException` for a failed native call (`JNU_ThrowIOExceptionWithLastError`): the system's reason for
`error`, or `fallback` when there is none.
+/
package(flint.java.io) noreturn throwLastError(int error, string fallback)
{
    import flint.java.io.ioexception : IOException;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    throw new IOException(error == 0 ? fallback : fileErrorText(error, scratch).idup);
}

/// Java's `FileNotFoundException(path, reason)` for a file that could not be opened: "`path` (`reason`)".
package(flint.java.io) noreturn throwNotFound(string path, int error)
{
    import flint.java.io.filenotfoundexception : FileNotFoundException;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    throw new FileNotFoundException((path ~ " (" ~ fileErrorText(error, scratch) ~ ")").idup);
}

/// The shared cold `NullPointerException` of the file streams (R8).
pragma(inline, false) package(flint.java.io) noreturn throwNullFile() pure
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException;
}

/// The `IOException` a closed file stream's native call throws: "Stream Closed".
pragma(inline, false) package(flint.java.io) noreturn throwStreamClosed() pure
{
    import flint.java.io.ioexception : IOException;

    throw new IOException("Stream Closed");
}

/// Open `path` in `mode` into `fd`, as the JDK's `fileOpen`: Java's `File.isInvalid` check ("Invalid file path" for a
/// NUL), then the open, whose failure is a `FileNotFoundException` naming the path and the reason.
package(flint.java.io) void openInto(FileDescriptor fd, string path, ubyte mode)
{
    import flint.java.io.filenotfoundexception : FileNotFoundException;
    import flint.os.file : FileOpenMode, openFile;

    foreach (c; path)
        if (c == '\0')
            throw new FileNotFoundException("Invalid file path");
    const outcome = openFile(path, cast(FileOpenMode) mode);
    if (outcome.failed)
        throwNotFound(path, outcome.error);
    fd.open(cast(int) outcome.value, mode == FileOpenMode.append);
}
