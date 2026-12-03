/*
 * Copyright (c) 2000, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/FileChannel.java
// Modified by the Flint authors: a flint:java-nio-channels-file leaf; getChannel is a UFCS function over the java.io streams; open takes StandardOpenOption and LinkOption values (R7, R18); MapMode is a struct (R15); map(MapMode, long, long, Arena) and open(Path, Set, FileAttribute...) are not declared; shared is shared_ (R19).
module flint.java.nio.channels.filechannel;

import flint.java.io.fileinputstream : FileInputStream;
import flint.java.io.fileoutputstream : FileOutputStream;
import flint.java.io.randomaccessfile : RandomAccessFile;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.filelock : FileLock;
import flint.java.nio.channels.gatheringbytechannel : GatheringByteChannel;
import flint.java.nio.channels.readablebytechannel : ReadableByteChannel;
import flint.java.nio.channels.scatteringbytechannel : ScatteringByteChannel;
import flint.java.nio.channels.seekablebytechannel : SeekableByteChannel;
import flint.java.nio.channels.spi.abstractinterruptiblechannel : AbstractInterruptibleChannel;
import flint.java.nio.channels.writablebytechannel : WritableByteChannel;
import flint.java.nio.file.linkoption : LinkOption;
import flint.java.nio.file.path : Path;
import flint.java.nio.file.standardopenoption : StandardOpenOption;

@safe:

// Whether every type is an open option FileChannel.open accepts.
private template allOpenOptions(Options...)
{
    static if (Options.length == 0)
        enum allOpenOptions = true;
    else
        enum allOpenOptions = (is(Options[0] == StandardOpenOption) || is(Options[0] == LinkOption))
            && allOpenOptions!(Options[1 .. $]);
}

/++
Java's `FileChannel`: reads, writes, maps and locks a file at a position it shares with the stream it came from.
Leaf of `flint:java-nio-channels-file` (coordinator's package decision, 2026-12-03), not re-exported by any
`flint.java.nio.channels` package module: import `flint.java.nio.channels.filechannel`.

`getChannel` of `FileInputStream`, `FileOutputStream` and `RandomAccessFile` is the free function below, called as
`stream.getChannel()` (UFCS) once this module is imported: `flint:java`, which declares the streams, can't depend on
this package. Each stream gets one channel, closed with it.

`open` opens a file by path (over `flint.os.filechannel`); its options are `StandardOpenOption` and `LinkOption` values,
since those D enums can't implement Java's `OpenOption` interface. `map` maps a region of the file into a
`MappedByteBuffer`.

Not declared yet: `open(Path, Set, FileAttribute...)` (no `FileAttribute`; a `Set` can't hold the option enums) and
`map(MapMode, long, long, Arena)` (no `MemorySegment`).
+/
abstract class FileChannel : AbstractInterruptibleChannel, SeekableByteChannel,
    GatheringByteChannel, ScatteringByteChannel
{
    /++
    Java's `FileChannel.MapMode`, a typesafe enum: a struct with `static immutable` constants and value equality
    (R15). `MapMode.init` stands for Java's `null`.
    +/
    static struct MapMode
    {
        private string name_;

        /// Read-only mapping; writing the buffer throws `ReadOnlyBufferException`.
        static immutable MapMode READ_ONLY = MapMode("READ_ONLY");
        /// Read-write mapping; changes reach the file, and other mappings of it, eventually.
        static immutable MapMode READ_WRITE = MapMode("READ_WRITE");
        /// Private (copy-on-write) mapping; changes never reach the file.
        static immutable MapMode PRIVATE = MapMode("PRIVATE");

        /// The constant's name.
        string toString() const pure nothrow @nogc
        {
            return name_;
        }
    }

    /// Java's protected constructor.
    protected this()
    {
    }

    /++
    Java's `open(Path, OpenOption...)`: open or create the file at `path`. With neither `READ` nor `WRITE`, the file is
    opened for reading, or for writing with `APPEND`. Throws `IllegalArgumentException` for `READ` with `APPEND` or
    `APPEND` with `TRUNCATE_EXISTING`, and `NoSuchFileException`, `FileAlreadyExistsException`,
    `AccessDeniedException` or `FileSystemException` (with the system's reason) when the file can't be opened. New
    files get mode 0666 less the umask.
    +/
    static FileChannel open(Options...)(Path path, Options options) if (allOpenOptions!Options)
    {
        import flint.java.nio.channels.internal.fileopen : openFileChannel;

        StandardOpenOption[Options.length] standard;
        size_t count;
        bool noFollowLinks;
        static foreach (i, Option; Options)
        {
            static if (is(Option == LinkOption))
                noFollowLinks = true;
            else
                standard[count++] = options[i];
        }
        return openFileChannel(path, standard[0 .. count], noFollowLinks);
    }

    /// Read into `dst` at the channel's position, advancing both; -1 at the end of the file.
    abstract override int read(ByteBuffer dst);

    /// Read into `dsts[offset .. offset + length]` in turn at the channel's position; -1 at the end of the file.
    abstract override long read(ByteBuffer[] dsts, int offset, int length);

    /// Read into every buffer of `dsts` in turn.
    final override long read(ByteBuffer[] dsts)
    {
        return read(dsts, 0, cast(int) dsts.length);
    }

    /// Write `src`'s remaining bytes at the channel's position (at the end for an append stream).
    abstract override int write(ByteBuffer src);

    /// Write `srcs[offset .. offset + length]` in turn.
    abstract override long write(ByteBuffer[] srcs, int offset, int length);

    /// Write every buffer of `srcs` in turn.
    final override long write(ByteBuffer[] srcs)
    {
        return write(srcs, 0, cast(int) srcs.length);
    }

    /// The channel's position.
    abstract override long position();

    /// Set the channel's position. Throws `IllegalArgumentException` for a negative position.
    abstract override FileChannel position(long newPosition);

    /// The file's size.
    abstract override long size();

    /// Shorten the file to `size` if it is longer, and clamp the position to it.
    abstract override FileChannel truncate(long size);

    /// Force the file's content (and metadata, when `metaData`) to the device.
    abstract void force(bool metaData);

    /// Copy up to `count` bytes from `position` to `target`, without moving this channel's position.
    abstract long transferTo(long position, long count, WritableByteChannel target);

    /// Copy up to `count` bytes from `src` into the file at `position`, without moving this channel's position.
    abstract long transferFrom(ReadableByteChannel src, long position, long count);

    /// Read into `dst` at `position`, without moving the channel's position.
    abstract int read(ByteBuffer dst, long position);

    /// Write `src` at `position`, without moving the channel's position.
    abstract int write(ByteBuffer src, long position);

    /// Lock `[position, position + size)`, waiting for it; a size of 0 locks to the end of the file whatever its
    /// length.
    abstract FileLock lock(long position, long size, bool shared_);

    /// Lock the whole file exclusively, waiting for it.
    final FileLock lock()
    {
        return lock(0L, long.max, false);
    }

    /// Try to lock `[position, position + size)`; `null` when another process holds a conflicting lock.
    abstract FileLock tryLock(long position, long size, bool shared_);

    /// Try to lock the whole file exclusively.
    final FileLock tryLock()
    {
        return tryLock(0L, long.max, false);
    }

    /++
    Map `size` bytes of the file from `position` into memory. A `READ_ONLY` buffer is read-only; `READ_WRITE` and
    `PRIVATE` need a writable channel (`NonWritableChannelException`), every mode a readable one
    (`NonReadableChannelException`). A file shorter than `position + size` is extended, which needs a writable
    channel. The mapping outlives the channel. Throws `IllegalArgumentException` for a negative position or size,
    an overflowing sum or a size above `int.max`, and `NullPointerException` ("Mode is null") for `MapMode.init`.

    Adapted from Java: a `()` template (never virtual) rather than an abstract method, so only programs that map files link the
    mapping engine (as `ByteBuffer`'s numeric views); `FileChannelImpl`, the only subclass, needs no override.
    +/
    imported!"flint.java.nio.mappedbytebuffer".MappedByteBuffer map()(MapMode mode, long position, long size)
    {
        import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
        import flint.java.nio.channels.internal.filechannelimpl : FileChannelImpl;
        import flint.java.nio.channels.internal.filemapping : mapChannel;

        auto channel = cast(FileChannelImpl) this;
        if (channel is null)
            throw new UnsupportedOperationException("map");
        return mapChannel(channel, mode, position, size);
    }
}

/// Java's `FileInputStream.getChannel` (UFCS): the stream's read-only channel, made on the first call.
FileChannel getChannel(FileInputStream stream)
{
    import flint.java.nio.channels.internal.filechannelimpl : channelOf;

    return channelOf(stream, stream.getFD(), true, false);
}

/// Java's `FileOutputStream.getChannel` (UFCS): the stream's write-only channel, made on the first call.
FileChannel getChannel(FileOutputStream stream)
{
    import flint.java.nio.channels.internal.filechannelimpl : channelOf;

    return channelOf(stream, stream.getFD(), false, true);
}

/// Java's `RandomAccessFile.getChannel` (UFCS): the file's channel, writable in an "rw" mode, made on the first call.
FileChannel getChannel(RandomAccessFile file)
{
    import flint.java.nio.channels.internal.filechannelimpl : channelOf, writableFile;

    return channelOf(file, file.getFD(), true, writableFile(file));
}
