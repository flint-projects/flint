/*
 * Copyright (c) 1996, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/PipedReader.java
// Modified by the Flint authors: a java-io leaf; waits poll with Thread.sleep instead of wait/notifyAll, as
// PipedInputStream's port does; char[] is a D wchar[] (R26: null is empty).
module flint.java.io.pipedreader;

import flint.java.io.pipedwriter : PipedWriter;
import flint.java.io.reader : Reader;
import flint.java.lang.thread : Thread;

@safe:

/++
Java's `PipedReader`: the reading end of a character pipe whose writing end is a `PipedWriter`, with a circular buffer
of UTF-16 code units between them. Leaf of `flint:java-io`, not re-exported by `flint.java.io`: import
`flint.java.io.pipedreader`.

A hand port, as `PipedInputStream`'s: Java waits on the reader's monitor (`wait(1000)`, `notifyAll`); here a blocked
reader or writer releases the monitor and sleeps in 1 to 10 ms steps (`Thread.sleep`), seeing data, a close or a dead
peer within about 10 ms. An interrupt while waiting throws `InterruptedIOException`. The pipe reports "Pipe broken"
two seconds after the writer died with nothing left to read, Java's two one-second waits; a writer blocked on a full
pipe whose reader died gets "Pipe broken" at once, as in Java.
+/
class PipedReader : Reader
{
    package(flint.java.io) bool closedByWriter;
    package(flint.java.io) shared bool closedByReader;
    package(flint.java.io) bool connected;
    package(flint.java.io) Thread readSide;
    package(flint.java.io) Thread writeSide;

    private enum int defaultPipeSize = 1024;

    // The circular buffer; `in_` is where the next unit goes (negative when empty, `out_` when full), `out_` where
    // the next one is read from (R19).
    package(flint.java.io) wchar[] buffer;
    package(flint.java.io) int in_ = -1;
    package(flint.java.io) int out_ = 0;

    /// A pipe connected to `src`, with the default buffer size. Throws `IOException` "Already connected".
    this(PipedWriter src)
    {
        this(src, defaultPipeSize);
    }

    /// A pipe connected to `src` with a `pipeSize`-unit buffer. Throws `IllegalArgumentException` "Pipe size <= 0".
    this(PipedWriter src, int pipeSize)
    {
        initPipe(pipeSize);
        connect(src);
    }

    /// An unconnected pipe with the default buffer size.
    this()
    {
        initPipe(defaultPipeSize);
    }

    /// An unconnected pipe with a `pipeSize`-unit buffer. Throws `IllegalArgumentException` "Pipe size <= 0".
    this(int pipeSize)
    {
        initPipe(pipeSize);
    }

    private void initPipe(int pipeSize)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException;

        if (pipeSize <= 0)
            throw new IllegalArgumentException("Pipe size <= 0");
        buffer = new wchar[pipeSize];
    }

    /// Connect this pipe to `src`; the same as `src.connect(this)`.
    void connect(PipedWriter src)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (src is null)
            throw new NullPointerException;
        src.connect(this);
    }

    /// A writer connected: reset the buffer indexes (`PipedWriter.connect`'s package access).
    package(flint.java.io) void connectedBy()
    {
        synchronized (this)
        {
            in_ = -1;
            out_ = 0;
            connected = true;
        }
    }

    /// Receive one code unit from the writer, waiting while the buffer is full (Java's `receive(int)`).
    package(flint.java.io) void receive(wchar c)
    {
        import flint.java.io.ioexception : IOException;

        bool entered;
        int steps;
        for (;;)
        {
            synchronized (this)
            {
                if (!entered)
                {
                    checkStateForReceive();
                    writeSide = Thread.currentThread();
                    entered = true;
                }
                if (in_ != out_)
                {
                    if (in_ < 0)
                    {
                        in_ = 0;
                        out_ = 0;
                    }
                    buffer[in_++] = c;
                    if (in_ >= buffer.length)
                        in_ = 0;
                    return;
                }
                if (readSide !is null && !readSide.isAlive())
                    throw new IOException("Pipe broken");
            }
            pause(steps);
        }
    }

    /// Receive `len` code units of `c` from `off`, one at a time (Java's `receive(char[], int, int)`).
    package(flint.java.io) void receive(scope const(wchar)[] c, int off, int len)
    {
        foreach (unit; c[off .. off + len])
            receive(unit);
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

    /// The writer closed its end: readers see the end once the buffer is empty.
    package(flint.java.io) void receivedLast()
    {
        synchronized (this)
            closedByWriter = true;
    }

    /++
    The next code unit as 0..65535, waiting until one arrives; -1 once the writer closed and the buffer is empty.
    Throws `IOException` "Pipe not connected", "Pipe closed", "Write end dead" or "Pipe broken".
    +/
    override int read()
    {
        bool entered, sawDead;
        long deadSince;
        int steps;
        for (;;)
        {
            synchronized (this)
            {
                if (!entered)
                {
                    checkReadable();
                    readSide = Thread.currentThread();
                    entered = true;
                }
                if (in_ >= 0)
                {
                    const int ret = buffer[out_++];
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
            pause(steps);
        }
    }

    alias read = Reader.read;

    /++
    Read up to `len` code units into `cbuf` from `off`, waiting for the first; fewer once the buffer runs empty, 0
    when `len` is 0, -1 at the end. The pipe's state is checked before the range: `IOException` first, then
    `IndexOutOfBoundsException`.
    +/
    override int read(scope wchar[] cbuf, int off, int len)
    {
        import flint.java.io.reader : checkFromIndexSize;

        synchronized (this)
            checkReadable();
        checkFromIndexSize(off, len, cbuf.length);
        if (len == 0)
            return 0;
        const c = read();
        if (c < 0)
            return -1;
        synchronized (this)
        {
            cbuf[off] = cast(wchar) c;
            int rlen = 1;
            while (in_ >= 0 && --len > 0)
            {
                cbuf[off + rlen] = buffer[out_++];
                rlen++;
                if (out_ >= buffer.length)
                    out_ = 0;
                if (in_ == out_)
                    in_ = -1;
            }
            return rlen;
        }
    }

    /// Whether a code unit is waiting. Throws as `read` does on entry.
    override bool ready()
    {
        synchronized (this)
        {
            checkReadable();
            return in_ >= 0;
        }
    }

    /// Close the reading end: the buffer empties and later writes fail with "Pipe closed".
    override void close()
    {
        import core.atomic : atomicStore;

        synchronized (this)
            in_ = -1;
        atomicStore(closedByReader, true);
    }

    // Java's checks on entry to read and ready: connected, open, and a writer that is alive or left data or closed.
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
