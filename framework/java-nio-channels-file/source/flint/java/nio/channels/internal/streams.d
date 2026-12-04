/*
 * Copyright (c) 2001, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/sun/nio/ch/ChannelInputStream.java
// Modified by the Flint authors: with ChannelOutputStream and Channels' ReadableByteChannelImpl and WritableByteChannelImpl, over ByteBuffer and the java.io streams.
/++
`sun.nio.ch.ChannelInputStream`, `ChannelOutputStream` and `Channels`' `ReadableByteChannelImpl` and
`WritableByteChannelImpl`: the adapters `Channels` returns. Internal to `flint:java-nio-channels-file`.
+/
module flint.java.nio.channels.internal.streams;

import flint.conc.parker : sectionOwner;
import flint.conc.parklock : newParkLock, ParkLock;
import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.readablebytechannel : ReadableByteChannel;
import flint.java.nio.channels.spi.abstractinterruptiblechannel : AbstractInterruptibleChannel;
import flint.java.nio.channels.writablebytechannel : WritableByteChannel;

@safe:

private enum int transferSize = 8192;

/// A stream reading a channel.
final class ChannelInputStream : InputStream
{
    private ReadableByteChannel ch_;

    package(flint.java.nio.channels) this(ReadableByteChannel ch) pure nothrow @nogc
    {
        ch_ = ch;
    }

    override int read()
    {
        ubyte[1] one;
        return read(one[], 0, 1) == 1 ? one[0] : -1;
    }

    override int read(scope ubyte[] b, int off, int len)
    {
        checkFromIndexSize(off, len, b.length);
        if (len == 0)
            return 0;
        auto copy = new byte[len];
        const n = ch_.read(ByteBuffer.wrap(copy));
        if (n > 0)
            b[off .. off + n] = cast(const(ubyte)[]) copy[0 .. n];
        return n;
    }

    override int available()
    {
        import flint.java.nio.channels.seekablebytechannel : SeekableByteChannel;

        if (auto seekable = cast(SeekableByteChannel) ch_)
        {
            const rem = seekable.size() - seekable.position();
            return rem <= 0 ? 0 : rem > int.max ? int.max : cast(int) rem;
        }
        return 0;
    }

    override void close()
    {
        ch_.close();
    }
}

/// A stream writing a channel.
final class ChannelOutputStream : OutputStream
{
    private WritableByteChannel ch_;

    package(flint.java.nio.channels) this(WritableByteChannel ch) pure nothrow @nogc
    {
        ch_ = ch;
    }

    override void write(int b)
    {
        const ubyte[1] one = [cast(ubyte) b];
        write(one[], 0, 1);
    }

    override void write(scope const(ubyte)[] b, int off, int len)
    {
        import flint.java.lang.runtimeexception : RuntimeException;

        checkFromIndexSize(off, len, b.length);
        if (len == 0)
            return;
        auto buffer = ByteBuffer.wrap(cast(byte[]) b[off .. off + len].dup);
        while (buffer.remaining() > 0)
            if (ch_.write(buffer) <= 0)
                throw new RuntimeException("no bytes written");
    }

    override void close()
    {
        ch_.close();
    }
}

/// A channel reading a stream (`Channels.ReadableByteChannelImpl`).
final class ReadableByteChannelImpl : AbstractInterruptibleChannel, ReadableByteChannel
{
    private InputStream in_;
    private ubyte[] buf_;
    // One transfer at a time (Java's readLock/writeLock); a waiting fiber suspends (ParkLock, not D's synchronized).
    private ParkLock lock_;

    package(flint.java.nio.channels) this(InputStream in_)
    {
        lock_ = newParkLock();
        this.in_ = in_;
    }

    override int read(ByteBuffer dst)
    {
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        if (!isOpen())
            throw new ClosedChannelException;
        const len = dst.remaining();
        int totalRead, bytesRead;
        // The stream may suspend the fiber (a socket or a pipe): flint.conc's park lock, not D's synchronized
        // (druntime's monitor is recursive per OS thread and would let another fiber of this worker in).
        auto self = sectionOwner();
        lock_.lock(self, long.max, null);
        scope (exit)
            lock_.unlock(self);
        {
            while (totalRead < len)
            {
                const bytesToRead = len - totalRead < transferSize ? len - totalRead : transferSize;
                if (buf_.length < bytesToRead)
                    buf_ = new ubyte[bytesToRead];
                if (totalRead > 0 && !(in_.available() > 0))
                    break;
                begin();
                scope (exit)
                    end(bytesRead > 0);
                bytesRead = in_.read(buf_, 0, bytesToRead);
                if (bytesRead < 0)
                    break;
                totalRead += bytesRead;
                dst.put(cast(const(byte)[]) buf_[0 .. bytesRead]);
            }
        }
        return bytesRead < 0 && totalRead == 0 ? -1 : totalRead;
    }

    protected override void implCloseChannel()
    {
        in_.close();
    }
}

/// A channel writing a stream (`Channels.WritableByteChannelImpl`).
final class WritableByteChannelImpl : AbstractInterruptibleChannel, WritableByteChannel
{
    private OutputStream out_;
    private byte[] buf_;
    // One transfer at a time (Java's readLock/writeLock); a waiting fiber suspends (ParkLock, not D's synchronized).
    private ParkLock lock_;

    package(flint.java.nio.channels) this(OutputStream out_)
    {
        lock_ = newParkLock();
        this.out_ = out_;
    }

    override int write(ByteBuffer src)
    {
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;

        if (!isOpen())
            throw new ClosedChannelException;
        const len = src.remaining();
        int totalWritten;
        // The stream may suspend the fiber (a socket or a pipe): flint.conc's park lock, not D's synchronized
        // (druntime's monitor is recursive per OS thread and would let another fiber of this worker in).
        auto self = sectionOwner();
        lock_.lock(self, long.max, null);
        scope (exit)
            lock_.unlock(self);
        {
            while (totalWritten < len)
            {
                const bytesToWrite = len - totalWritten < transferSize ? len - totalWritten : transferSize;
                if (buf_.length < bytesToWrite)
                    buf_ = new byte[bytesToWrite];
                src.get(buf_, 0, bytesToWrite);
                begin();
                scope (exit)
                    end(true);
                out_.write(cast(const(ubyte)[]) buf_, 0, bytesToWrite);
                totalWritten += bytesToWrite;
            }
        }
        return totalWritten;
    }

    protected override void implCloseChannel()
    {
        out_.close();
    }
}

/// The shared cold `NullPointerException` of `Channels` (R8).
pragma(inline, false) package(flint.java.nio.channels) noreturn throwNull(string what) pure
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException(what);
}

// Java's Objects.checkFromIndexSize.
private void checkFromIndexSize(int off, int len, size_t length)
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
    import flint.java.nio.channels.filelock : decimal;

    if (off < 0 || len < 0 || cast(size_t) off > length || cast(size_t) len > length - off)
        throw new IndexOutOfBoundsException("Range [" ~ decimal(off) ~ ", " ~ decimal(
                off) ~ " + " ~ decimal(len) ~ ") out of bounds for length " ~ decimal(cast(long) length));
}
