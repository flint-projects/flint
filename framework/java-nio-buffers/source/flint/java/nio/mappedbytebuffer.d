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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/MappedByteBuffer.java
// Includes the corresponding generated DirectByteBuffer and DirectByteBufferR view behavior.
// Modified by the Flint authors: a concrete class over a ByteBuffer whose storage is the mapping; the memory
// operations go through MappedMemory, which flint:java-nio-channels-file implements over flint.os.filechannel.
/** Java's `MappedByteBuffer`: a direct byte buffer over a memory-mapped file region. */
module flint.java.nio.mappedbytebuffer;

import flint.java.nio.buffer : checkRange;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.internal.buffercursor : BufferCursor;

@safe:

/++
Flint-internal: the mapping behind a `MappedByteBuffer` (the JDK's `FileChannelImpl.Unmapper` and the
`MappedMemoryUtils` natives). Offsets count from the start of the buffer's storage, a page boundary. The mapping
lives while any buffer over it is reachable, unless `pin` keeps it for good.
+/
interface MappedMemory
{
    /// Whether every page of `[offset, offset + length)` is resident in memory.
    bool isLoaded(size_t offset, size_t length);

    /// Bring `[offset, offset + length)` into memory.
    void load(size_t offset, size_t length);

    /// Write `[offset, offset + length)` back to the file. Throws `UncheckedIOException` when it can't.
    void force(size_t offset, size_t length);

    /// Keep the mapping until the process ends: a view escapes without a reference to any buffer.
    void pin() pure nothrow @nogc;
}

/++
Java's `MappedByteBuffer`: the buffer `FileChannel.map` returns, whose content is the mapped file region. A direct
buffer: `hasArray` is false and `array`/`arrayOffset` throw `UnsupportedOperationException`. `slice`, `duplicate`,
`asReadOnlyBuffer` and `compact` keep the mapping (the JDK's `DirectByteBuffer` views); the `as*Buffer` views pin it,
since they don't refer back to this buffer.

Adapted from Java: a concrete class whose constructor is internal (Java's is abstract and package-private, with the
package-private `DirectByteBuffer` and `DirectByteBufferR` as its classes); `toString` names those classes as Java
does.
+/
class MappedByteBuffer : ByteBuffer
{
    private MappedMemory memory_;

    package(flint.java.nio) this(byte[] bytes, int origin, BufferCursor cursor, bool readOnly, MappedMemory memory) pure
    {
        super(bytes, origin, cursor, readOnly);
        memory_ = memory;
    }

    /++
    Whether this buffer's content is likely resident in physical memory: a hint, as Java's is. An empty mapping is
    loaded.
    +/
    final bool isLoaded()
    {
        if (memory_ is null || capacity() == 0)
            return true;
        return memory_.isLoaded(origin, capacity());
    }

    /// Load this buffer's content into physical memory, as far as the system allows. Returns this buffer.
    final MappedByteBuffer load()
    {
        if (memory_ !is null && capacity() != 0)
            memory_.load(origin, capacity());
        return this;
    }

    /// Write every change to this buffer's content back to the file. Returns this buffer.
    final MappedByteBuffer force()
    {
        const cap = capacity();
        if (memory_ !is null && cap != 0)
            return force(0, cap);
        return this;
    }

    /++
    Write the changes to `[index, index + length)` back to the file. Throws `IndexOutOfBoundsException` when the
    range is outside the capacity (an empty mapping checks nothing). Returns this buffer.
    +/
    final MappedByteBuffer force(int index, int length)
    {
        const cap = capacity();
        if (memory_ is null || cap == 0)
            return this;
        checkFromIndexSize(index, length, cap);
        memory_.force(cast(size_t) origin + index, length);
        return this;
    }

    alias position = ByteBuffer.position;
    alias limit = ByteBuffer.limit;

    final override MappedByteBuffer position(int newPosition) pure
    {
        super.position(newPosition);
        return this;
    }

    final override MappedByteBuffer limit(int newLimit) pure
    {
        super.limit(newLimit);
        return this;
    }

    final override MappedByteBuffer mark() pure nothrow @nogc
    {
        super.mark();
        return this;
    }

    final override MappedByteBuffer reset() pure
    {
        super.reset();
        return this;
    }

    final override MappedByteBuffer clear() pure nothrow @nogc
    {
        super.clear();
        return this;
    }

    final override MappedByteBuffer flip() pure nothrow @nogc
    {
        super.flip();
        return this;
    }

    final override MappedByteBuffer rewind() pure nothrow @nogc
    {
        super.rewind();
        return this;
    }

    /// The remaining bytes as a new buffer over the same mapping.
    override MappedByteBuffer slice() pure
    {
        const pos = position();
        const lim = limit();
        const rem = pos <= lim ? lim - pos : 0;
        return new MappedByteBuffer(backing, origin + pos, BufferCursor(rem, 0, rem), readOnly, memory_);
    }

    /// `[index, index + length)` as a new buffer over the same mapping.
    override MappedByteBuffer slice(int index, int length) pure
    {
        checkRange(index, length, limit());
        return new MappedByteBuffer(backing, origin + index, BufferCursor(length, 0, length), readOnly, memory_);
    }

    /// A buffer over the same mapping with this buffer's position, limit and mark.
    override MappedByteBuffer duplicate() pure
    {
        return new MappedByteBuffer(backing, origin, cursor, readOnly, memory_);
    }

    /// A read-only buffer over the same mapping with this buffer's position, limit and mark.
    override ByteBuffer asReadOnlyBuffer() pure
    {
        return new MappedByteBuffer(backing, origin, cursor, true, memory_);
    }

    /// Move the remaining bytes to the start. Throws `ReadOnlyBufferException` for a read-only buffer.
    override MappedByteBuffer compact() pure
    {
        super.compact();
        return this;
    }

    override bool isDirect() const pure nothrow @nogc
    {
        return true;
    }

    override bool hasArray() const pure nothrow @nogc
    {
        return false;
    }

    /// Throws `UnsupportedOperationException`: a direct buffer has no array.
    override byte[] array() pure
    {
        throwNoArray();
    }

    /// Throws `UnsupportedOperationException`: a direct buffer has no array.
    override int arrayOffset() const pure
    {
        throwNoArray();
    }

    override string toString() pure nothrow
    {
        return summary(readOnly ? "java.nio.DirectByteBufferR" : "java.nio.DirectByteBuffer");
    }

    protected override void retainStorage() pure nothrow @nogc
    {
        if (memory_ !is null)
            memory_.pin();
    }
}

/++
Flint-internal (the JDK's `Util.newMappedByteBuffer` and `newMappedByteBufferR`): a buffer of `capacity` bytes at
`bytes[origin .. origin + capacity]`, over `memory` (null for an empty mapping).
+/
MappedByteBuffer newMappedByteBuffer(byte[] bytes, int origin, int capacity, bool readOnly, MappedMemory memory) pure
{
    return new MappedByteBuffer(bytes, origin, BufferCursor(capacity, 0, capacity), readOnly, memory);
}

pragma(inline, false) private noreturn throwNoArray() pure
{
    import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

    throw new UnsupportedOperationException;
}

// Java's Objects.checkFromIndexSize(index, length, capacity).
private void checkFromIndexSize(int index, int length, int capacity) pure
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
    import flint.java.nio.buffer : labelledValue;

    if (index < 0 || length < 0 || index > capacity || length > capacity - index)
        throw new IndexOutOfBoundsException(labelledValue("Range [", index) ~ labelledValue(", ",
                index) ~ labelledValue(" + ", length) ~ labelledValue(") out of bounds for length ", capacity));
}
