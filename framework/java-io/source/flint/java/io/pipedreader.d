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
// Modified by the Flint authors: the porter's draft; char[] is a D wchar[] (R26: null is empty), synchronized, wait and
// notifyAll are the Flint per-object monitor (flint.java.util.concurrent.locks.internal.monitor).
module flint.java.io.pipedreader;

import flint.java.io.pipedwriter : PipedWriter;
import flint.java.io.reader : Reader;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.locks.internal.monitor : enterSynchronized;
import flint.java.util.concurrent.locks.internal.monitor : exitSynchronized;
import flint.java.util.concurrent.locks.internal.monitor : objectNotifyAll;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.io.ioexception : IOException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.io.PipedReader sha256:21d158783394d80fb21786bf3e4966d3f1c32d83e9596115a1d82ba68ad2d683
/// Piped character-input streams.
class PipedReader : Reader
{
    package bool closedByWriter = false;
    package bool closedByReader = false;
    package bool connected = false;
    package Thread readSide;
    package Thread writeSide;
    /// The size of the pipe's circular input buffer.
    private enum int DEFAULT_PIPE_SIZE = 1024;
    /// The circular buffer into which incoming data is placed.
    package wchar[] buffer;
    /// The index of the position in the circular buffer at which the next character of data will be stored when
    /// received from the connected piped writer. `in < 0` implies the buffer is empty, `in == out` implies the buffer
    /// is full
    package int in_ = -1;
    /// The index of the position in the circular buffer at which the next character of data will be read by this piped
    /// reader.
    package int out_ = 0;

    alias read = Reader.read;

    /// Creates a `PipedReader` so that it is connected to the piped writer `src`. Data written to `src` will then be
    /// available as input from this stream.
    this(PipedWriter src)
    {
        // port:body java.io.PipedReader#<init>(PipedWriter)
        this(src, DEFAULT_PIPE_SIZE);
        // port:end-body
    }

    /// Creates a `PipedReader` so that it is connected to the piped writer `src` and uses the specified pipe size for
    /// the pipe's buffer. Data written to `src` will then be available as input from this stream.
    this(PipedWriter src, int pipeSize)
    {
        // port:body java.io.PipedReader#<init>(PipedWriter,int)
        initPipe(pipeSize);
        connect(src);
        // port:end-body
    }

    /// Creates a `PipedReader` so that it is not yet `connected`. It must be `java.io.PipedReader) connected` to a
    /// `PipedWriter` before being used.
    this()
    {
        // port:body java.io.PipedReader#<init>()
        initPipe(DEFAULT_PIPE_SIZE);
        // port:end-body
    }

    /// Creates a `PipedReader` so that it is not yet `connected` and uses the specified pipe size for the pipe's
    /// buffer. It must be `java.io.PipedReader) connected` to a `PipedWriter` before being used.
    this(int pipeSize)
    {
        // port:body java.io.PipedReader#<init>(int)
        initPipe(pipeSize);
        // port:end-body
    }

    private void initPipe(int pipeSize)
    {
        // port:body java.io.PipedReader#initPipe(int)
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (pipeSize <= 0)
            throw new IllegalArgumentException("Pipe size <= 0");
        buffer = new wchar[pipeSize];
        // port:end-body
    }

    /// Causes this piped reader to be connected to the piped writer `src`. If this object is already connected to some
    /// other piped writer, an `IOException` is thrown. If `src` is an unconnected piped writer and `snk` is an
    /// unconnected piped reader, they may be connected by either the call: {@snippet lang=java : snk.connect(src) } or
    /// the call: {@snippet lang=java : src.connect(snk) } The two calls have the same effect.
    void connect(PipedWriter src)
    {
        // port:translated java.io.PipedReader#connect(PipedWriter): B3 B12 B22
        if (src is null)
            throwNullPointerException();
        src.connect(this);
    }

    /// Receives a char of data. This method will block if no input is available.
    package void receive(int c)
    {
        // port:body java.io.PipedReader#receive(int)
        import flint.java.io.interruptedioexception : InterruptedIOException;
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.interruptedexception : InterruptedException;
        import flint.java.util.concurrent.locks.internal.monitor : objectWait;

        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        if (!connected)
            throw new IOException("Pipe not connected");
        else if (closedByWriter || closedByReader)
            throw new IOException("Pipe closed");
        else if (readSide !is null && !readSide.isAlive())
            throw new IOException("Read end dead");
        writeSide = Thread.currentThread();
        while (in_ == out_)
        {
            if (readSide !is null && !readSide.isAlive())
                throw new IOException("Pipe broken");
            // full: kick any waiting readers
            objectNotifyAll(this);
            try
                objectWait(this, 1000);
            catch (InterruptedException)
                throw new InterruptedIOException;
        }
        if (in_ < 0)
        {
            in_ = 0;
            out_ = 0;
        }
        buffer[in_++] = cast(wchar) c;
        if (in_ >= buffer.length)
            in_ = 0;
        // port:end-body
    }

    /// Receives data into an array of characters. This method will block until some input is available.
    package void receive(wchar[] c, int off, int len)
    {
        // port:body java.io.PipedReader#receive(char[],int,int)
        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        while (--len >= 0)
            receive(c[off++]);
        // port:end-body
    }

    /// Notifies all waiting threads that the last character of data has been received.
    package void receivedLast()
    {
        // port:translated java.io.PipedReader#receivedLast(): B2 B9 B12 B27
        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        closedByWriter = true;
        objectNotifyAll(this);
    }

    /// Reads the next character of data from this piped stream. If no character is available because the end of the
    /// stream has been reached, the value `-1` is returned. This method blocks until input data is available, the end
    /// of the stream is detected, or an exception is thrown.
    override int read()
    {
        // port:body java.io.PipedReader#read()
        import flint.java.io.interruptedioexception : InterruptedIOException;
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.interruptedexception : InterruptedException;
        import flint.java.util.concurrent.locks.internal.monitor : objectWait;

        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        checkReadable(this);
        readSide = Thread.currentThread();
        int trials = 2;
        while (in_ < 0)
        {
            if (closedByWriter)
                return -1; // closed by writer, return EOF
            if (writeSide !is null && !writeSide.isAlive() && --trials < 0)
                throw new IOException("Pipe broken");
            // might be a writer waiting
            objectNotifyAll(this);
            try
                objectWait(this, 1000);
            catch (InterruptedException)
                throw new InterruptedIOException;
        }
        const int ret = buffer[out_++];
        if (out_ >= buffer.length)
            out_ = 0;
        if (in_ == out_)
            in_ = -1; // now empty
        return ret;
        // port:end-body
    }

    /// {@inheritDoc} Fewer than `len` characters will be read if `len` exceeds the pipe's buffer size.
    override int read(scope wchar[] cbuf, int off, int len)
    {
        // port:body java.io.PipedReader#read(char[],int,int)
        import flint.java.io.reader : checkFromIndexSize;

        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        checkReadable(this);
        checkFromIndexSize(off, len, cbuf.length);
        if (len == 0)
            return 0;
        // possibly wait on the first character
        const c = read();
        if (c < 0)
            return -1;
        cbuf[off] = cast(wchar) c;
        int rlen = 1;
        while (in_ >= 0 && --len > 0)
        {
            cbuf[off + rlen] = buffer[out_++];
            rlen++;
            if (out_ >= buffer.length)
                out_ = 0;
            if (in_ == out_)
                in_ = -1; // now empty
        }
        return rlen;
        // port:end-body
    }

    /// Tell whether this stream is ready to be read. A piped character stream is ready if the circular buffer is not
    /// empty.
    override bool ready()
    {
        // port:body java.io.PipedReader#ready()
        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        checkReadable(this);
        return in_ >= 0;
        // port:end-body
    }

    /// Closes this piped stream and releases any system resources associated with the stream.
    override void close()
    {
        // port:translated java.io.PipedReader#close(): B2 B4 B9
        in_ = -1;
        closedByReader = true;
    }
}

@("port:oracle java.io.PipedReader#<init>()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto made = new PipedReader();
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
}

@("port:oracle java.io.PipedReader#<init>(PipedWriter)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null))));
}

@("port:oracle java.io.PipedReader#<init>(PipedWriter,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-1)))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 2))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 7))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 10))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 31))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 64))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-100)))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 255))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_535))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_536))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, int.min))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647)))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 305_419_896))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)))));
}

@("port:oracle java.io.PipedReader#<init>(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(0))));
    {
        auto made = new PipedReader(1);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    assert(threw!IllegalArgumentException(collectException(new PipedReader((-1)))));
    {
        auto made = new PipedReader(2);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(3);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(7);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(10);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(31);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(32);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(63);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(64);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(100);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    assert(threw!IllegalArgumentException(collectException(new PipedReader((-100)))));
    {
        auto made = new PipedReader(255);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(256);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(1000);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(65_535);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    {
        auto made = new PipedReader(65_536);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    assert(threw!IllegalArgumentException(collectException(new PipedReader(int.min))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader((-2_147_483_647)))));
    {
        auto made = new PipedReader(305_419_896);
        assert(threw!IOException(collectException(made.read())));
        assert(threw!IOException(collectException(made.ready())));
    }
    assert(threw!IllegalArgumentException(collectException(new PipedReader((-305_419_896)))));
}

@("port:oracle java.io.PipedReader#close()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1).close())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-1)).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 2).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 7).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 10).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 31).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 64).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).close())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-100)).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 255).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_535).close())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_536).close())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, int.min).close())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647)).close());
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).close())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)).close());
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.io.PipedReader#connect(PipedWriter)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 0;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 1;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = (-1);
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 2;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 3;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 7;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 10;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 31;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 32;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 63;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 64;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 100;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = (-100);
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 255;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 256;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 1000;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 65_535;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 65_536;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = int.min;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = (-2_147_483_647);
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = 305_419_896;
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(PipedWriter) null;
        auto c2 = (-305_419_896);
        auto a1 = cast(PipedWriter) null;
        auto thrown = collectException(new PipedReader(c1, c2).connect(a1));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.io.PipedReader#initPipe(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).initPipe(0))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1).initPipe(1))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-1)).initPipe((-1)));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 2).initPipe(2))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3).initPipe(3))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 7).initPipe(7))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 10).initPipe(10))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 31).initPipe(31))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32).initPipe(32))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63).initPipe(63))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 64).initPipe(64))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).initPipe(100))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-100)).initPipe((-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 255).initPipe(255))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256).initPipe(256))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).initPipe(1000))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 65_535).initPipe(65_535));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 65_536).initPipe(65_536));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, int.min).initPipe(int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647))
                .initPipe((-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).initPipe(305_419_896));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)).initPipe(
                (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).initPipe(1000))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32).initPipe(31))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).initPipe(63))));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-1)).initPipe(2))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).initPipe(2))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63).initPipe(int.min))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).initPipe(7));
        assert(threw!NullPointerException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).initPipe(10))));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3).initPipe((-100)))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).initPipe((-305_419_896)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-1)).initPipe(10));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_535).initPipe(32))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 65_535).initPipe(int.min));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).initPipe(7));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 256).initPipe(2_147_483_647));
        assert(threw!NullPointerException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).initPipe(3))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647)).initPipe(31));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).initPipe(100))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-1)).initPipe(10));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-1)).initPipe(100));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256).initPipe(63))));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)).initPipe(1000));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.io.PipedReader#ready()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1).ready())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-1)).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 2).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 7).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 10).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 31).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 64).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).ready())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, (-100)).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 255).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_535).ready())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 65_536).ready())));
    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, int.min).ready())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647)).ready());
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).ready())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)).ready());
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.io.PipedReader#receivedLast()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(new PipedReader(cast(PipedWriter) null, 0).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1).receivedLast())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-1)).receivedLast());
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 2).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 3).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 7).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 10).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 31).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 32).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 63).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 64).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 100).receivedLast())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-100)).receivedLast());
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 255).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 256).receivedLast())));
    assert(threw!NullPointerException(collectException(new PipedReader(cast(PipedWriter) null, 1000).receivedLast())));
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 65_535).receivedLast());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 65_536).receivedLast());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, int.min).receivedLast());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-2_147_483_647)).receivedLast());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, 305_419_896).receivedLast());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new PipedReader(cast(PipedWriter) null, (-305_419_896)).receivedLast());
        assert(threw!IllegalArgumentException(thrown));
    }
}
// port:end

// Java's checks on entry to read and ready: connected, open, and a writer that is alive, left data or closed.
private void checkReadable(PipedReader reader)
{
    import flint.java.io.ioexception : IOException;

    if (!reader.connected)
        throw new IOException("Pipe not connected");
    else if (reader.closedByReader)
        throw new IOException("Pipe closed");
    else if (reader.writeSide !is null && !reader.writeSide.isAlive() && !reader.closedByWriter && reader.in_ < 0)
        throw new IOException("Write end dead");
}
