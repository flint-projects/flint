/*
 * Copyright (c) 2001, 2022, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/FileLock.java
// Modified by the Flint authors: a flint:java-nio-channels-file leaf; no AsynchronousFileChannel constructor; toString names the D class; shared is shared_ (R19).
module flint.java.nio.channels.filelock;

import flint.java.lang.autocloseable : AutoCloseable;
import flint.java.nio.channels.channel : Channel;
import flint.java.nio.channels.filechannel : FileChannel;

@safe:

/++
Java's `FileLock`: a lock on a region of a file, taken through `FileChannel.lock` or `tryLock`. Leaf of
`flint:java-nio-channels-file`: import `flint.java.nio.channels.filelock`. The `AsynchronousFileChannel`
constructor is not declared (no asynchronous file channel yet).
+/
abstract class FileLock : AutoCloseable
{
    private Channel channel_;
    private long position_;
    private long size_;
    private bool sharedLock_;

    /++
    Java's protected constructor for a lock on `[position, position + size)` of `channel`, shared or exclusive.
    Throws `NullPointerException` "Null channel" and `IllegalArgumentException` "Negative position", "Negative
    size" or "Negative position + size".
    +/
    protected this(FileChannel channel, long position, long size, bool shared_)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (channel is null)
            throw new NullPointerException("Null channel");
        if (position < 0)
            throw new IllegalArgumentException("Negative position");
        if (size < 0)
            throw new IllegalArgumentException("Negative size");
        if (position + size < 0)
            throw new IllegalArgumentException("Negative position + size");
        channel_ = channel;
        position_ = position;
        size_ = size;
        sharedLock_ = shared_;
    }

    /// The file channel the lock was taken on.
    final FileChannel channel()
    {
        return cast(FileChannel) channel_;
    }

    /// The channel the lock was taken on.
    Channel acquiredBy()
    {
        return channel_;
    }

    /// The first byte of the locked region.
    final long position() const pure nothrow @nogc
    {
        return position_;
    }

    /// The size of the locked region in bytes.
    final long size() const pure nothrow @nogc
    {
        return size_;
    }

    /// Whether the lock is shared (a read lock).
    final bool isShared() const pure nothrow @nogc
    {
        return sharedLock_;
    }

    /// Whether the region overlaps `[position, position + size)`; a size of 0 means to the end of the file.
    final bool overlaps(long position, long size) const pure nothrow @nogc
    {
        if (size < 0)
            return false;
        if (position_ + size_ <= position)
            return false;
        if (size > 0)
        {
            // Java's Math.addExact: a sum past long.max is beyond position_.
            const sum = position + size;
            if (!(position > 0 && sum < 0) && sum <= position_)
                return false;
        }
        return true;
    }

    /// Whether the lock is still held.
    abstract bool isValid();

    /// Release the lock. Throws `ClosedChannelException` when its channel is closed.
    abstract void release();

    /// Release the lock (Java's `AutoCloseable.close`).
    final override void close()
    {
        release();
    }

    /// `ClassName[position:size shared|exclusive valid|invalid]`, as Java's `toString`, with the D class name.
    final override string toString()
    {
        return typeid(this).name ~ "[" ~ decimal(position_) ~ ":" ~ decimal(size_) ~ " " ~ (sharedLock_
                ? "shared" : "exclusive") ~ " " ~ (isValid() ? "valid" : "invalid") ~ "]";
    }
}

package(flint.java.nio.channels) string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t at = digits.length;
    ulong magnitude = value < 0 ? -cast(ulong) value : value;
    do
    {
        digits[--at] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude != 0);
    return (value < 0 ? "-" : "") ~ digits[at .. $].idup;
}
