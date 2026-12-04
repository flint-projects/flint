/*
 * Copyright (c) 1995, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/PipedInputStream.java
// Modified by the Flint authors: a java-io leaf; waits poll with Thread.sleep instead of wait/notifyAll; arrays are D ubyte slices (R26).
module flint.java.io.pipedinputstream;

import flint.java.io.inputstream : InputStream;
import flint.java.io.pipedoutputstream : PipedOutputStream;
import flint.java.lang.thread : Thread;

@safe:

/++
Java's `PipedInputStream`: the reading end of a pipe whose writing end is a `PipedOutputStream`, with a circular
buffer between them. Leaf of `flint:java-io`, not re-exported by `flint.java.io` (which `flint:java` owns and which
can't depend on this package): import `flint.java.io.pipedinputstream`.

A hand port: the porter leaves the reading and writing threads (`readSide`, `writeSide`) pending because
`java.lang.Thread` has no mapping row, and every body uses them. Java waits on the stream's monitor (`wait(1000)`,
`notifyAll`); here a blocked reader or writer releases the monitor and sleeps the logical thread in 1 to 10 ms
steps (`Thread.sleep`), re-checking the pipe and the other side's liveness on each step, so it sees data, a close or
a dead peer within about 10 ms. An interrupt while waiting throws `InterruptedIOException`, as in Java. The pipe
reports "Pipe broken" two seconds after the writer died with nothing left to read, Java's two one-second waits.
A `null` array argument counts as empty (R26). `in` and `out` are `in_` and `out_` (R19).
+/
class PipedInputStream : InputStream
{
    package(flint.java.io) bool closedByWriter;
    package(flint.java.io) shared bool closedByReader;
    package(flint.java.io) bool connected;
    package(flint.java.io) Thread readSide;
    package(flint.java.io) Thread writeSide;

    private enum int DEFAULT_PIPE_SIZE = 1024;

    /// The default size of the pipe's circular buffer.
    protected enum int PIPE_SIZE = DEFAULT_PIPE_SIZE;

    /// The circular buffer into which incoming data is placed.
    protected ubyte[] buffer;

    /// Where the next received byte goes; negative when the buffer is empty, equal to `out_` when it is full (R19).
    protected int in_ = -1;

    /// Where the next byte is read from (R19).
    protected int out_ = 0;

    /// A pipe connected to `src`, with the default buffer size. Throws `IOException` "Already connected".
    this(PipedOutputStream src)
    {
        this(src, DEFAULT_PIPE_SIZE);
    }

    /// A pipe connected to `src` with a `pipeSize`-byte buffer. Throws `IllegalArgumentException` "Pipe Size <= 0".
    this(PipedOutputStream src, int pipeSize)
    {
        initPipe(pipeSize);
        connect(src);
    }

    /// An unconnected pipe with the default buffer size.
    this()
    {
        initPipe(DEFAULT_PIPE_SIZE);
    }

    /// An unconnected pipe with a `pipeSize`-byte buffer. Throws `IllegalArgumentException` "Pipe Size <= 0".
    this(int pipeSize)
    {
        initPipe(pipeSize);
    }

    private void initPipe(int pipeSize)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (pipeSize <= 0)
            throw new IllegalArgumentException("Pipe Size <= 0");
        buffer = new ubyte[pipeSize];
    }

    /// Connect this pipe to `src`; the same as `src.connect(this)`.
    void connect(PipedOutputStream src)
    {
        import flint.java.io.internal.checks : rejectNullIoArgument;

        if (src is null)
            rejectNullIoArgument();
        src.connect(this);
    }

    /// Receive one byte from the writer, waiting while the buffer is full.
    protected void receive(int b)
    {
        int steps;
        for (;;)
        {
            synchronized (this)
            {
                checkStateForReceive();
                writeSide = Thread.currentThread();
                if (in_ != out_)
                {
                    if (in_ < 0)
                    {
                        in_ = 0;
                        out_ = 0;
                    }
                    buffer[in_++] = cast(ubyte) b;
                    if (in_ >= buffer.length)
                        in_ = 0;
                    return;
                }
            }
            pause(steps);
        }
    }

    /// Java's package access to `in`, `out` and `receive(int)` (R28 same-package forwarders): reset the buffer
    /// indexes when a writer connects.
    package(flint.java.io) void connectedBy()
    {
        synchronized (this)
        {
            in_ = -1;
            out_ = 0;
            connected = true;
        }
    }

    /// The writer's one-byte write (R28 forwarder of the protected `receive(int)`).
    package(flint.java.io) void receiveByte(int b)
    {
        receive(b);
    }

    /// Receive `len` bytes of `b` from `off` from the writer, waiting while the buffer is full.
    package(flint.java.io) void receiveBytes(scope const(ubyte)[] b, int off, int len)
    {
        int bytesToTransfer = len;
        int steps;
        while (bytesToTransfer > 0)
        {
            synchronized (this)
            {
                checkStateForReceive();
                writeSide = Thread.currentThread();
                while (bytesToTransfer > 0 && in_ != out_)
                {
                    int nextTransferAmount;
                    if (out_ < in_)
                        nextTransferAmount = cast(int) buffer.length - in_;
                    else if (in_ < out_)
                    {
                        if (in_ == -1)
                        {
                            in_ = out_ = 0;
                            nextTransferAmount = cast(int) buffer.length - in_;
                        }
                        else
                            nextTransferAmount = out_ - in_;
                    }
                    if (nextTransferAmount > bytesToTransfer)
                        nextTransferAmount = bytesToTransfer;
                    buffer[in_ .. in_ + nextTransferAmount] = b[off .. off + nextTransferAmount];
                    bytesToTransfer -= nextTransferAmount;
                    off += nextTransferAmount;
                    in_ += nextTransferAmount;
                    if (in_ >= buffer.length)
                        in_ = 0;
                }
                if (bytesToTransfer == 0)
                    return;
            }
            pause(steps);
        }
    }

    private void checkStateForReceive()
    {
        import core.atomic : atomicLoad;
        import flint.java.io.ioexception : IOException;

        if (!connected)
            throw new IOException("Pipe not connected");
        else if (closedByWriter || atomicLoad(closedByReader))
            throw new IOException("Pipe closed");
        else if (readSide !is null && !readSide.isAlive())
            throw new IOException("Read end dead");
    }

    /// The writer closed its end: readers see the end of the stream once the buffer is empty.
    package(flint.java.io) void receivedLast()
    {
        synchronized (this)
            closedByWriter = true;
    }

    /// The next byte as 0..255, waiting until one arrives; -1 once the writer closed and the buffer is empty.
    /// Throws `IOException` "Pipe not connected", "Pipe closed", "Write end dead" or "Pipe broken".
    override int read()
    {
        import core.atomic : atomicLoad;
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.system : System;

        bool waiting, sawDead;
        long deadSince;
        int steps;
        for (;;)
        {
            synchronized (this)
            {
                if (!waiting)
                    checkReadable();
                readSide = Thread.currentThread();
                if (in_ >= 0)
                {
                    const ret = buffer[out_++];
                    if (out_ >= buffer.length)
                        out_ = 0;
                    if (in_ == out_)
                        in_ = -1;
                    return ret;
                }
                if (closedByWriter)
                    return -1;
                if (writeSide !is null && !writeSide.isAlive())
                    checkBroken(sawDead, deadSince);
            }
            waiting = true;
            pause(steps);
        }
    }

    // Java's checks on entry to read(): connected, open, and a writer that is alive or left data or closed.
    private void checkReadable()
    {
        import core.atomic : atomicLoad;
        import flint.java.io.ioexception : IOException;

        if (!connected)
            throw new IOException("Pipe not connected");
        else if (atomicLoad(closedByReader))
            throw new IOException("Pipe closed");
        else if (writeSide !is null && !writeSide.isAlive() && !closedByWriter && in_ < 0)
            throw new IOException("Write end dead");
    }

    // Java's two one-second waits for a writer that died while the reader waited, then "Pipe broken".
    private static void checkBroken(ref bool sawDead, ref long deadSince)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.system : System;

        const now = System.nanoTime();
        if (!sawDead)
        {
            sawDead = true;
            deadSince = now;
        }
        else if (now - deadSince >= 2_000_000_000L)
            throw new IOException("Pipe broken");
    }

    /// Read up to `len` bytes into `b` from `off`, waiting for the first; fewer once the buffer runs empty, 0 when
    /// `len` is 0, -1 at the end. Throws `IndexOutOfBoundsException` for a range outside `b`.
    override int read(scope ubyte[] b, int off, int len)
    {
        checkFromIndexSize(off, len, b.length);
        if (len == 0)
            return 0;
        const c = read();
        if (c < 0)
            return -1;
        synchronized (this)
        {
            b[off] = cast(ubyte) c;
            int rlen = 1;
            while (in_ >= 0 && len > 1)
            {
                int available = in_ > out_ ? (cast(int) buffer.length - out_ < in_ - out_
                        ? cast(int) buffer.length - out_ : in_ - out_) : cast(int) buffer.length - out_;
                if (available > len - 1)
                    available = len - 1;
                b[off + rlen .. off + rlen + available] = buffer[out_ .. out_ + available];
                out_ += available;
                rlen += available;
                len -= available;
                if (out_ >= buffer.length)
                    out_ = 0;
                if (in_ == out_)
                    in_ = -1;
            }
            return rlen;
        }
    }

    /// The bytes readable without blocking.
    override int available()
    {
        synchronized (this)
        {
            if (in_ < 0)
                return 0;
            else if (in_ == out_)
                return cast(int) buffer.length;
            else if (in_ > out_)
                return in_ - out_;
            else
                return in_ + cast(int) buffer.length - out_;
        }
    }

    /// Close the reading end: the buffer empties and later writes fail with "Pipe closed".
    override void close()
    {
        import core.atomic : atomicStore;

        atomicStore(closedByReader, true);
        synchronized (this)
            in_ = -1;
    }

    // Java's wait(1000) without the monitor: sleep a short, growing step, ending on an interrupt as Java's wait does.
    private static void pause(ref int steps)
    {
        import flint.java.io.interruptedioexception : InterruptedIOException;
        import flint.java.lang.interruptedexception : InterruptedException;

        const millis = steps < 4 ? 1 << steps : 10;
        if (steps < 4)
            ++steps;
        try
            Thread.sleep(millis);
        catch (InterruptedException)
            throw new InterruptedIOException;
    }
}

/// Java's `Objects.checkFromIndexSize(off, len, length)`: `IndexOutOfBoundsException` "Range [off, off + len) out of
/// bounds for length length" unless `0 <= off <= off + len <= length`.
package(flint.java.io) void checkFromIndexSize(int off, int len, size_t length)
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

    if (off < 0 || len < 0 || cast(size_t) off > length || cast(size_t) len > length - off)
        throw new IndexOutOfBoundsException("Range [" ~ decimal(off) ~ ", " ~ decimal(
                off) ~ " + " ~ decimal(len) ~ ") out of bounds for length " ~ decimal(cast(long) length));
}

private string decimal(long value) pure nothrow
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
