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

// Ported from openjdk 21.0.13: src/java.base/share/classes/sun/nio/ch/FileChannelImpl.java (map, mapInternal, Unmapper)
// and src/java.base/share/classes/java/nio/MappedMemoryUtils.java
// Modified by the Flint authors: over flint.os.filechannel's MappedRegion, which the collector releases.
/++
`FileChannel.map` over the `os.filechannel` engine. Internal to `flint:java-nio-channels-file`: only `FileChannel.map`'s
instances import it, so programs that don't map files don't link it.
+/
module flint.java.nio.channels.internal.filemapping;

import flint.java.io.ioexception : IOException;
import flint.java.nio.channels.filechannel : FileChannel;
import flint.java.nio.channels.internal.filechannelimpl : FileChannelImpl, NonReadable, NonWritable,
    check, require, throwLastError;
import flint.java.nio.mappedbytebuffer : MappedByteBuffer, MappedMemory;
import flint.os.filechannel : MapProtection, MappedRegion;

@safe:

/// `FileChannelImpl.map`: map `size` bytes of `channel`'s file from `position` in `mode`.
MappedByteBuffer mapChannel(FileChannelImpl channel, FileChannel.MapMode mode, long position, long size)
{
    import flint.java.nio.mappedbytebuffer : newMappedByteBuffer;
    import flint.os.filechannel : resizeFile;
    import flint.os.file : fileLength;

    alias MapMode = FileChannel.MapMode;
    checkMap(channel, mode, position, size);
    const protection = mode == MapMode.READ_ONLY ? MapProtection.readOnly
        : mode == MapMode.READ_WRITE ? MapProtection.readWrite : MapProtection.copyOnWrite;
    const readOnly = !channel.writable || protection == MapProtection.readOnly;
    MappedRegion region;
    long pagePosition;
    synchronized (channel)
    {
        const fileSize = check(fileLength(channel.descriptor), "Size failed");
        if (fileSize < position + size)
        {
            if (!channel.writable)
                throwIO("Channel not open for writing - cannot extend file to required size");
            require(resizeFile(channel.descriptor, position + size), "Truncation failed");
        }
        if (size == 0)
            return newMappedByteBuffer(null, 0, 0, readOnly, null);
        pagePosition = mapRegion(channel.descriptor, protection, position, cast(size_t) size, region);
    }
    return newMappedByteBuffer(cast(byte[]) region.bytes, cast(int) pagePosition, cast(int) size,
            readOnly, new ChannelMapping(region));
}

// map's and mapInternal's checks, in the JDK's order.
private void checkMap(FileChannelImpl channel, FileChannel.MapMode mode, long position, long size)
{
    import flint.java.lang.nullpointerexception : NullPointerException;
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    if (size > int.max)
        throwIllegal("Size exceeds Integer.MAX_VALUE");
    if (mode == FileChannel.MapMode.init)
        throw new NullPointerException("Mode is null");
    channel.ensureOpen();
    if (position < 0L)
        throwIllegal("Negative position");
    if (size < 0L)
        throwIllegal("Negative size");
    if (position + size < 0)
        throwIllegal("Position + size overflow");
    if (mode != FileChannel.MapMode.READ_ONLY && !channel.writable)
        throw new NonWritable;
    if (!channel.readable)
        throw new NonReadable;
}

// nd.map, with the JDK's retry after a collection when the address space is exhausted. Returns the page position of
// `position` in the mapping.
private long mapRegion(int descriptor, MapProtection protection, long position, size_t size, out MappedRegion region)
{
    import core.memory : GC;
    import flint.os.filechannel : ChannelFailure, channelFailure, mapFile;

    auto mapped = mapFile(descriptor, protection, position, size, region);
    if (mapped.failed && channelFailure(mapped.error) == ChannelFailure.noMemory)
    {
        GC.collect();
        mapped = mapFile(descriptor, protection, position, size, region);
        if (mapped.failed && channelFailure(mapped.error) == ChannelFailure.noMemory)
            throwIO("Map failed"); // Java's cause, OutOfMemoryError("Map failed"), is not ported
    }
    if (mapped.failed)
        throwLastError(mapped.error, "Map failed");
    return mapped.value;
}

/++
The mapping behind the buffers `map` returns (`FileChannelImpl.Unmapper` and the `MappedMemoryUtils` natives): a
`flint.os.filechannel.MappedRegion`, released when the collector finds no buffer referring to this object.
+/
private final class ChannelMapping : MappedMemory
{
    private MappedRegion region_;

    this(MappedRegion region) pure nothrow @nogc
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
        import flint.java.io.uncheckedioexception : UncheckedIOException;
        import flint.os.file : fileErrorText;

        const synced = region_.sync(offset, length);
        if (!synced.failed)
            return;
        char[24] scratch;
        throw new UncheckedIOException(ioFailure(fileErrorText(synced.error, scratch).idup));
    }

    void pin() pure nothrow @nogc
    {
        region_.pin();
    }
}

pragma(inline, false) private noreturn throwIllegal(string message)
{
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException(message);
}

pragma(inline, false) private noreturn throwIO(string message)
{
    throw ioFailure(message);
}

private IOException ioFailure(string message) pure nothrow
{
    return new IOException(message);
}
