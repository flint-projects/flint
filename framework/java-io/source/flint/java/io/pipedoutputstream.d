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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/PipedOutputStream.java
// Modified by the Flint authors: a java-io leaf; flush has no monitor to notify (readers poll).
module flint.java.io.pipedoutputstream;

import flint.java.io.outputstream : OutputStream;
import flint.java.io.pipedinputstream : PipedInputStream;

@safe:

/++
Java's `PipedOutputStream`: the writing end of a pipe whose reading end is a `PipedInputStream`. Leaf of
`flint:java-io`, not re-exported by `flint.java.io`: import `flint.java.io.pipedoutputstream`. A hand port with its
reading end (see `PipedInputStream`). A `null` array argument counts as empty (R26).
+/
class PipedOutputStream : OutputStream
{
    private PipedInputStream sink;

    /// A pipe end connected to `snk`. Throws `IOException` "Already connected".
    this(PipedInputStream snk)
    {
        connect(snk);
    }

    /// An unconnected pipe end.
    this() pure nothrow @nogc
    {
    }

    /// Connect to `snk`. Throws `NullPointerException` for `null` and `IOException` "Already connected" when either
    /// end is connected.
    void connect(PipedInputStream snk)
    {
        import flint.java.io.internal.checks : rejectNullIoArgument;
        import flint.java.io.ioexception : IOException;

        synchronized (this)
        {
            if (snk is null)
                rejectNullIoArgument();
            else if (sink !is null || snk.connected)
                throw new IOException("Already connected");
            sink = snk;
            snk.connectedBy();
        }
    }

    /// Write the low eight bits of `b`, waiting while the pipe is full. Throws `IOException` "Pipe not connected",
    /// "Pipe closed" or "Read end dead".
    override void write(int b)
    {
        import flint.java.io.ioexception : IOException;

        auto snk = current();
        if (snk is null)
            throw new IOException("Pipe not connected");
        snk.receiveByte(b);
    }

    /// Write `len` bytes of `b` from `off`, waiting while the pipe is full. Throws `IndexOutOfBoundsException` for a
    /// range outside `b`, after "Pipe not connected".
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.io.pipedinputstream : checkFromIndexSize;

        auto snk = current();
        if (snk is null)
            throw new IOException("Pipe not connected");
        checkFromIndexSize(off, len, b.length);
        if (len == 0)
            return;
        snk.receiveBytes(b, off, len);
    }

    /// Wake a reader waiting on the pipe: here readers poll, so there is nothing to do but check the connection.
    override void flush()
    {
    }

    /// Close the writing end: the reader sees the end of the stream once it has read what was written.
    override void close()
    {
        auto snk = current();
        if (snk !is null)
            snk.receivedLast();
    }

    private PipedInputStream current()
    {
        synchronized (this)
            return sink;
    }
}
