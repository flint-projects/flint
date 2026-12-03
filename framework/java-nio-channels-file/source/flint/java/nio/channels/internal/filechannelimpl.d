/*
 * Copyright (c) 2000, 2024, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/sun/nio/ch/FileChannelImpl.java
// Modified by the Flint authors: over flint.os.file and flint.os.filechannel: the stream's descriptor and position, or a descriptor FileChannel.open opened; locks tracked per channel; map over flint.os.filechannel's MappedRegion; no direct buffers.
/++
`sun.nio.ch.FileChannelImpl` and `FileLockImpl` over the `os.file` engine: the `FileChannel` that `getChannel`
returns for a file stream. Internal to `flint:java-nio-channels-file`.
+/
module flint.java.nio.channels.internal.filechannelimpl;

import flint.java.io.closeable : Closeable;
import flint.java.io.filedescriptor : FileDescriptor;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.filechannel : FileChannel;
import flint.java.nio.channels.filelock : FileLock;
import flint.java.nio.channels.readablebytechannel : ReadableByteChannel;
import flint.java.nio.channels.writablebytechannel : WritableByteChannel;
import flint.java.nio.mappedbytebuffer : MappedByteBuffer, MappedMemory;

@safe:

/// The channel of `stream` (made once, closed with it), reading and writing `fd`.
package(flint.java.nio.channels) FileChannel channelOf(Stream)(Stream stream, FileDescriptor fd,
        bool readable, bool writable)
{
    bool closed;
    auto channel = cast(FileChannelImpl) stream.channel(() => new FileChannelImpl(fd, readable,
            writable, stream), closed);
    if (closed)
        channel.close();
    return channel;
}

/// Whether a `RandomAccessFile` was opened for writing.
package(flint.java.nio.channels) bool writableFile(File)(File file)
{
    return file.writableMode;
}

/++
`FileChannel.open` (`UnixChannelFactory.newFileChannel` and `UnixFileSystemProvider.newFileChannel`): the options'
flags, their defaults and checks, the open, and the JDK's exception for a failure.
+/
package(flint.java.nio.channels) FileChannel openFileChannel(imported!"flint.java.nio.file.path".Path path,
        scope const(imported!"flint.java.nio.file.standardopenoption".StandardOpenOption)[] options, bool noFollowLinks)
{
    import flint.java.lang.runtimeexception : IllegalArgumentException;
    import flint.os.filechannel : openChannel;

    if (path is null)
        throwNull();
    auto flags = channelOptions(options);
    flags.noFollowLinks = noFollowLinks;
    if (!flags.read && !flags.write)
    {
        if (flags.append)
            flags.write = true;
        else
            flags.read = true;
    }
    if (flags.read && flags.append)
        throw new IllegalArgumentException("READ + APPEND not allowed");
    if (flags.append && flags.truncateExisting)
        throw new IllegalArgumentException("APPEND + TRUNCATE_EXISTING not allowed");
    const file = path.toString();
    enum int mode666 = 6 * 64 + 6 * 8 + 6; // UnixFileModeAttribute.ALL_READWRITE
    const opened = openChannel(file, flags, mode666);
    if (opened.failed)
        throwOpenFailure(file, opened.error, !flags.createNew && (flags.noFollowLinks || flags.deleteOnClose));
    return new FileChannelImpl(cast(int) opened.value, flags.read, flags.write, flags.append);
}

// UnixChannelFactory.Flags.toFlags for the standard options (SPARSE is ignored).
private imported!"flint.os.filechannel".ChannelOptions channelOptions(scope const(
        imported!"flint.java.nio.file.standardopenoption".StandardOpenOption)[] options) pure nothrow @nogc
{
    import flint.java.nio.file.standardopenoption : StandardOpenOption;
    import flint.os.filechannel : ChannelOptions;

    ChannelOptions flags;
    foreach (option; options) final switch (option)
    {
    case StandardOpenOption.READ:
        flags.read = true;
        break;
    case StandardOpenOption.WRITE:
        flags.write = true;
        break;
    case StandardOpenOption.APPEND:
        flags.append = true;
        break;
    case StandardOpenOption.TRUNCATE_EXISTING:
        flags.truncateExisting = true;
        break;
    case StandardOpenOption.CREATE:
        flags.create = true;
        break;
    case StandardOpenOption.CREATE_NEW:
        flags.createNew = true;
        break;
    case StandardOpenOption.DELETE_ON_CLOSE:
        flags.deleteOnClose = true;
        break;
    case StandardOpenOption.SPARSE:
        break;
    case StandardOpenOption.SYNC:
        flags.sync = true;
        break;
    case StandardOpenOption.DSYNC:
        flags.dataSync = true;
        break;
    }
    return flags;
}

// UnixChannelFactory's ELOOP message under NOFOLLOW_LINKS, else UnixException.translateToIOException(file, null).
private noreturn throwOpenFailure(string file, int error, bool noFollow)
{
    import flint.java.io.ioexception : IOException;
    import flint.java.nio.file.accessdeniedexception : AccessDeniedException;
    import flint.java.nio.file.filealreadyexistsexception : FileAlreadyExistsException;
    import flint.java.nio.file.filesystemexception : FileSystemException;
    import flint.java.nio.file.nosuchfileexception : NoSuchFileException;
    import flint.os.filechannel : ChannelFailure, channelFailure;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    const reason = fileErrorText(error, scratch).idup;
    final switch (channelFailure(error))
    {
    case ChannelFailure.accessDenied:
        throw new AccessDeniedException(file, null, null);
    case ChannelFailure.notFound:
        throw new NoSuchFileException(file, null, null);
    case ChannelFailure.alreadyExists:
        throw new FileAlreadyExistsException(file, null, null);
    case ChannelFailure.loop:
        if (noFollow)
            throw new IOException(reason ~ " (NOFOLLOW_LINKS specified)");
        throw new FileSystemException(file, null, reason ~ " or unable to access attributes of symbolic link");
    case ChannelFailure.noMemory:
    case ChannelFailure.other:
        throw new FileSystemException(file, null, reason);
    }
}

/// `FileChannelImpl`: a channel over a stream's descriptor, sharing its position, or over a descriptor of its own.
final class FileChannelImpl : FileChannel
{
    private FileDescriptor fd_; // null for a channel FileChannel.open made
    private int ownFd_ = -1; // that channel's descriptor, -1 once closed
    private bool readable_, writable_, append_;
    private Closeable parent_;
    private FileLockImpl[] locks_;

    package(flint.java.nio.channels) this(FileDescriptor fd, bool readable, bool writable, Closeable parent)
    {
        fd_ = fd;
        readable_ = readable;
        writable_ = writable;
        append_ = fd.appending;
        parent_ = parent;
    }

    // A channel over `descriptor`, which it owns: closing the channel closes it, as does the collector when the
    // channel is unreachable and still open (the JDK's Closer, registered with the common Cleaner).
    private this(int descriptor, bool readable, bool writable, bool append)
    {
        ownFd_ = descriptor;
        readable_ = readable;
        writable_ = writable;
        append_ = append;
    }

    ~this() nothrow @nogc
    {
        import flint.os.file : closeFile;

        if (ownFd_ > 2)
            cast(void) closeFile(ownFd_);
    }

    override int read(ByteBuffer dst)
    {
        import flint.os.file : readFile;

        ensureOpen();
        if (!readable_)
            throw new NonReadable;
        synchronized (this)
            return transferIn(dst, (scope ubyte[] into) => readFile(descriptor, into));
    }

    override long read(ByteBuffer[] dsts, int offset, int length)
    {
        checkFromIndexSize(offset, length, dsts.length);
        ensureOpen();
        if (!readable_)
            throw new NonReadable;
        long total;
        foreach (dst; dsts[offset .. offset + length])
        {
            if (!dst.hasRemaining())
                continue;
            const want = dst.remaining();
            const count = read(dst);
            if (count < 0)
                return total == 0 ? -1 : total;
            total += count;
            if (count < want)
                break;
        }
        return total;
    }

    override int write(ByteBuffer src)
    {
        import flint.os.file : writeFile;

        ensureOpen();
        if (!writable_)
            throw new NonWritable;
        synchronized (this)
            return transferOut(src, (scope const(ubyte)[] from) => writeFile(descriptor, from));
    }

    override long write(ByteBuffer[] srcs, int offset, int length)
    {
        checkFromIndexSize(offset, length, srcs.length);
        ensureOpen();
        if (!writable_)
            throw new NonWritable;
        long total;
        foreach (src; srcs[offset .. offset + length])
            total += write(src);
        return total;
    }

    override long position()
    {
        import flint.os.file : fileLength, filePosition;

        ensureOpen();
        synchronized (this)
            return check(append_ ? fileLength(descriptor) : filePosition(descriptor), "Position failed");
    }

    override FileChannel position(long newPosition)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.os.file : seekFile;

        ensureOpen();
        if (newPosition < 0)
            throw new IllegalArgumentException;
        synchronized (this)
            require(seekFile(descriptor, newPosition), "Seek failed");
        return this;
    }

    override long size()
    {
        import flint.os.file : fileLength;

        ensureOpen();
        return check(fileLength(descriptor), "Size failed");
    }

    override FileChannel truncate(long newSize)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.os.file : fileLength, filePosition, seekFile, setFileLength;

        ensureOpen();
        if (newSize < 0)
            throw new IllegalArgumentException("Negative size");
        if (!writable_)
            throw new NonWritable;
        synchronized (this)
        {
            const current = check(fileLength(descriptor), "Size failed");
            long p = check(filePosition(descriptor), "Position failed");
            if (newSize < current)
                require(setFileLength(descriptor, newSize), "Truncation failed");
            if (p > newSize)
                p = newSize;
            require(seekFile(descriptor, p), "Seek failed");
        }
        return this;
    }

    override void force(bool metaData)
    {
        import flint.os.file : syncFile;

        ensureOpen();
        require(syncFile(descriptor), "Force failed");
    }

    override long transferTo(long position, long count, WritableByteChannel target)
    {
        checkTransferTo(target, position, count);
        const sz = size();
        if (position > sz)
            return 0;
        long remaining = count < sz - position ? count : sz - position;
        long transferred;
        auto buffer = ByteBuffer.allocate(8192);
        while (remaining > 0)
        {
            buffer.clear();
            if (remaining < buffer.capacity())
                buffer.limit(cast(int) remaining);
            const n = read(buffer, position + transferred);
            if (n <= 0)
                break;
            buffer.flip();
            while (buffer.hasRemaining())
                cast(void) target.write(buffer);
            transferred += n;
            remaining -= n;
        }
        return transferred;
    }

    // transferTo's checks, in the JDK's order.
    private void checkTransferTo(WritableByteChannel target, long position, long count)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        ensureOpen();
        if (target is null)
            throwNull();
        if (!target.isOpen())
            throw new ClosedChannelException;
        if (!readable_)
            throw new NonReadable;
        if (auto file = cast(FileChannelImpl) target)
            if (!file.writable_)
                throw new NonWritable;
        if (position < 0 || count < 0)
            throw new IllegalArgumentException;
    }

    override long transferFrom(ReadableByteChannel src, long position, long count)
    {
        checkTransferFrom(src, position, count);
        // transferFromArbitraryChannel: write what each read returns, stopping on a short write or an I/O failure
        // after progress.
        const capacity = count < 8192 ? cast(int) count : 8192;
        auto buffer = ByteBuffer.allocate(capacity);
        long transferred;
        long pos = position;
        try
        {
            while (transferred < count)
            {
                buffer.limit(cast(int)(count - transferred < 8192 ? count - transferred : 8192));
                const nr = src.read(buffer);
                if (nr <= 0)
                    break;
                buffer.flip();
                const nw = write(buffer, pos);
                transferred += nw;
                if (nw != nr)
                    break;
                pos += nw;
                buffer.clear();
            }
        }
        catch (imported!"flint.java.io.ioexception".IOException failure)
        {
            if (transferred == 0)
                throw failure;
        }
        return transferred;
    }

    // transferFrom's checks, in the JDK's order.
    private void checkTransferFrom(ReadableByteChannel src, long position, long count)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        ensureOpen();
        if (src is null)
            throwNull();
        if (!src.isOpen())
            throw new ClosedChannelException;
        if (auto file = cast(FileChannelImpl) src)
            if (!file.readable_)
                throw new NonReadable;
        if (!writable_)
            throw new NonWritable;
        if (position < 0 || count < 0)
            throw new IllegalArgumentException;
    }

    override int read(ByteBuffer dst, long position)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.os.file : readFileAt;

        if (dst is null)
            throwNull();
        if (position < 0)
            throw new IllegalArgumentException("Negative position");
        ensureOpen();
        if (!readable_)
            throw new NonReadable;
        return transferIn(dst, (scope ubyte[] into) => readFileAt(descriptor, into, position));
    }

    override int write(ByteBuffer src, long position)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;
        import flint.os.file : writeFileAt;

        if (src is null)
            throwNull();
        if (position < 0)
            throw new IllegalArgumentException("Negative position");
        ensureOpen();
        if (!writable_)
            throw new NonWritable;
        return transferOut(src, (scope const(ubyte)[] from) => writeFileAt(descriptor, from, position));
    }

    override FileLock lock(long position, long size, bool shared_)
    {
        return takeLock(position, size, shared_, true);
    }

    override FileLock tryLock(long position, long size, bool shared_)
    {
        return takeLock(position, size, shared_, false);
    }

    /// Release `lock` (`FileChannelImpl.release`).
    package(flint.java.nio.channels) void release(FileLockImpl lock)
    {
        import flint.os.file : unlockFile;

        ensureOpen();
        require(unlockFile(descriptor, lock.position(), lock.size()), "Release failed");
        synchronized (this)
            foreach (i, held; locks_)
                if (held is lock)
                {
                    locks_ = locks_[0 .. i] ~ locks_[i + 1 .. $];
                    break;
                }
    }

    protected override void implCloseChannel()
    {
        import flint.os.file : closeFile, unlockFile;

        if (descriptor() == -1)
            return;
        FileLockImpl[] held;
        synchronized (this)
        {
            held = locks_;
            locks_ = null;
        }
        foreach (lock; held)
            if (lock.isValid())
            {
                cast(void) unlockFile(descriptor, lock.position(), lock.size());
                lock.invalidate();
            }
        if (parent_ !is null)
        {
            parent_.close();
            return;
        }
        const fd = ownFd_;
        ownFd_ = -1;
        require(closeFile(fd), "Close failed");
    }

    override MappedByteBuffer map(MapMode mode, long position, long size)
    {
        import flint.java.nio.mappedbytebuffer : newMappedByteBuffer;
        import flint.os.filechannel : MapProtection, MappedRegion, resizeFile;
        import flint.os.file : fileLength;

        checkMap(mode, position, size);
        const protection = mode == MapMode.READ_ONLY ? MapProtection.readOnly
            : mode == MapMode.READ_WRITE ? MapProtection.readWrite : MapProtection.copyOnWrite;
        const readOnly = !writable_ || protection == MapProtection.readOnly;
        MappedRegion region;
        long pagePosition;
        synchronized (this)
        {
            const fileSize = check(fileLength(descriptor), "Size failed");
            if (fileSize < position + size)
            {
                import flint.java.io.ioexception : IOException;

                if (!writable_)
                    throw new IOException("Channel not open for writing - cannot extend file to required size");
                require(resizeFile(descriptor, position + size), "Truncation failed");
            }
            if (size == 0)
                return newMappedByteBuffer(null, 0, 0, readOnly, null);
            pagePosition = mapRegion(protection, position, cast(size_t) size, region);
        }
        return newMappedByteBuffer(cast(byte[]) region.bytes, cast(int) pagePosition, cast(int) size,
                readOnly, new ChannelMapping(region));
    }

    // map's and mapInternal's checks, in the JDK's order.
    private void checkMap(MapMode mode, long position, long size)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.lang.runtimeexception : IllegalArgumentException;

        if (size > int.max)
            throw new IllegalArgumentException("Size exceeds Integer.MAX_VALUE");
        if (mode == MapMode.init)
            throw new NullPointerException("Mode is null");
        ensureOpen();
        if (position < 0L)
            throw new IllegalArgumentException("Negative position");
        if (size < 0L)
            throw new IllegalArgumentException("Negative size");
        if (position + size < 0)
            throw new IllegalArgumentException("Position + size overflow");
        if (mode != MapMode.READ_ONLY && !writable_)
            throw new NonWritable;
        if (!readable_)
            throw new NonReadable;
    }

    // nd.map, with the JDK's retry after a collection when the address space is exhausted. Returns the page
    // position of `position` in the mapping.
    private long mapRegion(imported!"flint.os.filechannel".MapProtection protection, long position,
            size_t size, out imported!"flint.os.filechannel".MappedRegion region)
    {
        import core.memory : GC;
        import flint.java.io.ioexception : IOException;
        import flint.os.filechannel : ChannelFailure, channelFailure, mapFile;

        auto mapped = mapFile(descriptor, protection, position, size, region);
        if (mapped.failed && channelFailure(mapped.error) == ChannelFailure.noMemory)
        {
            GC.collect();
            mapped = mapFile(descriptor, protection, position, size, region);
            if (mapped.failed && channelFailure(mapped.error) == ChannelFailure.noMemory)
                throw new IOException("Map failed"); // Java's cause, OutOfMemoryError("Map failed"), is not ported

        }
        if (mapped.failed)
            throwLastError(mapped.error, "Map failed");
        return mapped.value;
    }

    private FileLock takeLock(long position, long size, bool shared_, bool wait)
    {
        import flint.java.nio.channels.filelockinterruptionexception : FileLockInterruptionException;
        import flint.java.nio.channels.overlappingfilelockexception : OverlappingFileLockException;
        import flint.os.file : LockResult, lockFile;

        ensureOpen();
        if (shared_ && !readable_)
            throw new NonReadable;
        if (!shared_ && !writable_)
            throw new NonWritable;
        if (size == 0)
            size = long.max - (position > 0 ? position : 0);
        auto lock = new FileLockImpl(this, position, size, shared_);
        synchronized (this)
        {
            foreach (held; locks_)
                if (held.overlaps(position, size))
                    throw new OverlappingFileLockException;
            locks_ ~= lock;
        }
        const result = lockFile(descriptor, position, size, shared_, wait);
        if (result.failed || result.value != LockResult.locked)
            dropLock(lock);
        if (result.failed)
            throwLastError(result.error, "Lock failed");
        if (result.value == LockResult.interrupted)
            throw new FileLockInterruptionException;
        return result.value == LockResult.unavailable ? null : lock;
    }

    private void dropLock(FileLockImpl lock)
    {
        synchronized (this)
            foreach (i, held; locks_)
                if (held is lock)
                {
                    locks_ = locks_[0 .. i] ~ locks_[i + 1 .. $];
                    break;
                }
    }

    private int descriptor()
    {
        return fd_ !is null ? fd_.descriptor : ownFd_;
    }

    private void ensureOpen()
    {
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        if (!isOpen())
            throw new ClosedChannelException;
    }
}

/++
The mapping behind the buffers `map` returns (`FileChannelImpl.Unmapper` and the `MappedMemoryUtils` natives): a
`flint.os.filechannel.MappedRegion`, released when the collector finds no buffer referring to this object.
+/
private final class ChannelMapping : MappedMemory
{
    private imported!"flint.os.filechannel".MappedRegion region_;

    this(imported!"flint.os.filechannel".MappedRegion region) pure nothrow @nogc
    {
        region_ = region;
    }

    bool isLoaded(size_t offset, size_t length)
    {
        const resident = region_.resident(offset, length);
        if (resident.failed)
            throwLastError(resident.error, "mincore failed");
        return resident.value == 1;
    }

    void load(size_t offset, size_t length)
    {
        const loaded = region_.load(offset, length);
        if (loaded.failed)
            throwLastError(loaded.error, "madvise failed");
    }

    void force(size_t offset, size_t length)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.io.uncheckedioexception : UncheckedIOException;
        import flint.os.file : fileErrorText;

        const synced = region_.sync(offset, length);
        if (!synced.failed)
            return;
        char[24] scratch;
        throw new UncheckedIOException(new IOException(fileErrorText(synced.error, scratch).idup));
    }

    void pin() pure nothrow @nogc
    {
        region_.pin();
    }
}

/// `sun.nio.ch.FileLockImpl`: a lock a `FileChannelImpl` holds.
final class FileLockImpl : FileLock
{
    import core.atomic : atomicLoad, atomicStore;

    private shared bool invalid_;

    package(flint.java.nio.channels) this(FileChannelImpl channel, long position, long size, bool shared_)
    {
        super(channel, position, size, shared_);
    }

    override bool isValid()
    {
        return !atomicLoad(invalid_);
    }

    package(flint.java.nio.channels) void invalidate()
    {
        atomicStore(invalid_, true);
    }

    override void release()
    {
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        auto channel = cast(FileChannelImpl) acquiredBy();
        synchronized (this)
        {
            if (!channel.isOpen())
                throw new ClosedChannelException;
            if (isValid())
            {
                channel.release(this);
                invalidate();
            }
        }
    }
}

private alias NonReadable = imported!"flint.java.nio.channels.nonreadablechannelexception".NonReadableChannelException;
private alias NonWritable = imported!"flint.java.nio.channels.nonwritablechannelexception".NonWritableChannelException;

// Read into `dst`'s remaining bytes with `call`, advancing its position; -1 at the end of the file, 0 when `dst` is
// full.
private int transferIn(ByteBuffer dst, scope imported!"flint.os.file".FileOutcome delegate(scope ubyte[]) @safe call)
{
    const want = dst.remaining();
    if (want == 0)
        return 0;
    auto scratch = new ubyte[want];
    const outcome = call(scratch);
    if (outcome.failed)
        throwLastError(outcome.error, "Read failed");
    if (outcome.value == 0)
        return -1;
    const n = cast(int) outcome.value;
    dst.put(cast(const(byte)[]) scratch[0 .. n]);
    return n;
}

// Write `src`'s remaining bytes with `call`, advancing its position by what was written.
private int transferOut(ByteBuffer src,
        scope imported!"flint.os.file".FileOutcome delegate(scope const(ubyte)[]) @safe call)
{
    const want = src.remaining();
    if (want == 0)
        return 0;
    auto scratch = new byte[want];
    src.get(scratch, 0, want);
    const outcome = call(cast(const(ubyte)[]) scratch);
    src.position(src.position() - want + cast(int)(outcome.value < 0 ? 0 : outcome.value));
    if (outcome.failed)
        throwLastError(outcome.error, "Write failed");
    return cast(int) outcome.value;
}

private void require(imported!"flint.os.file".FileOutcome outcome, string fallback)
{
    if (outcome.failed)
        throwLastError(outcome.error, fallback);
}

private long check(imported!"flint.os.file".FileOutcome outcome, string fallback)
{
    if (outcome.failed)
        throwLastError(outcome.error, fallback);
    return outcome.value;
}

private noreturn throwLastError(int error, string fallback)
{
    import flint.java.io.ioexception : IOException;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    throw new IOException(error == 0 ? fallback : fileErrorText(error, scratch).idup);
}

pragma(inline, false) private noreturn throwNull() pure
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException;
}

// Java's Objects.checkFromIndexSize(offset, length, size).
private void checkFromIndexSize(int offset, int length, size_t size)
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
    import flint.java.nio.channels.filelock : decimal;

    if (offset < 0 || length < 0 || cast(size_t) offset > size || cast(size_t) length > size - offset)
        throw new IndexOutOfBoundsException("Range [" ~ decimal(offset) ~ ", " ~ decimal(
                offset) ~ " + " ~ decimal(length) ~ ") out of bounds for length " ~ decimal(cast(long) size));
}
