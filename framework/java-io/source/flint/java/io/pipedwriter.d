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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/PipedWriter.java
// Modified by the Flint authors: a java-io leaf over Flint's Writer; synchronized and notifyAll are the Flint
// per-object monitor (flint.java.util.concurrent.locks.internal.monitor), as in PipedReader.
module flint.java.io.pipedwriter;

import flint.java.io.pipedreader : PipedReader;
import flint.java.io.writer : Writer;
import flint.java.util.concurrent.locks.internal.monitor : enterSynchronized, exitSynchronized;

@safe:

/++
Java's `PipedWriter`: the writing end of a character pipe whose reading end is a `PipedReader`. Leaf of
`flint:java-io`, not re-exported by `flint.java.io`: import `flint.java.io.pipedwriter`. A hand port with its reading
end (see `PipedReader`): a writer blocked on a full pipe waits on the reader's monitor until a read frees room.

Flint's `Writer` takes UTF-8 text: `write(const(char)[])` sends its UTF-16 code units (an invalid sequence as U+FFFD),
and the UTF-16 overloads send their units as they are, so a surrogate pair split across calls arrives whole, as in
Java. `write(dchar)` is Java's `write(int)`: the low 16 bits as one code unit.
+/
class PipedWriter : Writer
{
    private PipedReader sink;
    private bool closed;

    /// A pipe end connected to `snk`. Throws `IOException` "Already connected".
    this(PipedReader snk)
    {
        connect(snk);
    }

    /// An unconnected pipe end.
    this() pure nothrow @nogc
    {
    }

    /++
    Connect to `snk`. Throws `NullPointerException` for `null`, `IOException` "Already connected" when either end is
    connected, and "Pipe closed" when either end is closed.
    +/
    void connect(PipedReader snk)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.lang.nullpointerexception : NullPointerException;

        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        if (snk is null)
            throw new NullPointerException;
        else if (sink !is null || snk.connected)
            throw new IOException("Already connected");
        else if (snk.closedByReader || closed)
            throw new IOException("Pipe closed");
        sink = snk;
        snk.in_ = -1;
        snk.out_ = 0;
        snk.connected = true;
    }

    alias write = Writer.write;

    /// Java's `write(int)`: send the low 16 bits of `c` as one code unit, waiting while the pipe is full. Throws
    /// `IOException` "Pipe not connected", "Pipe closed", "Read end dead" or "Pipe broken".
    override void write(dchar c)
    {
        connected().receive(c & 0xFFFF);
    }

    /// Send `len` code units of `cbuf` from `off`. Throws `IndexOutOfBoundsException` for a range outside `cbuf`,
    /// after "Pipe not connected".
    override void write(scope const(wchar)[] cbuf, int off, int len)
    {
        import flint.java.io.reader : checkFromIndexSize;

        auto snk = connected();
        checkFromIndexSize(off, len, cbuf.length);
        auto units = cbuf[off .. off + len].dup;
        snk.receive(units, 0, len);
    }

    /// Send `text`'s UTF-16 code units (Java's `write(String)`).
    override void write(scope const(char)[] text)
    {
        import flint.engine.aot.text : decodeUtf8;

        auto snk = connected();
        size_t i;
        while (i < text.length)
        {
            const dchar c = decodeUtf8(text, i);
            if (c >= 0x10000)
            {
                snk.receive(0xD800 + ((c - 0x10000) >> 10));
                snk.receive(0xDC00 + ((c - 0x10000) & 0x3FF));
            }
            else
                snk.receive(c);
        }
    }

    /// Wake a reader waiting for characters. Throws `IOException` "Pipe closed" when either end is closed.
    override void flush()
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.util.concurrent.locks.internal.monitor : objectNotifyAll;

        enterSynchronized(this);
        scope (exit)
            exitSynchronized(this);
        if (sink !is null)
        {
            if (sink.closedByReader || closed)
                throw new IOException("Pipe closed");
            enterSynchronized(sink);
            scope (exit)
                exitSynchronized(sink);
            objectNotifyAll(sink);
        }
    }

    /// Close the writing end: the reader sees the end once it has read what was written.
    override void close()
    {
        closed = true;
        if (sink !is null)
            sink.receivedLast();
    }

    private PipedReader connected()
    {
        import flint.java.io.ioexception : IOException;

        if (sink is null)
            throw new IOException("Pipe not connected");
        return sink;
    }
}
