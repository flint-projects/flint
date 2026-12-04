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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/io/Reader.java
// Modified by the Flint authors: a java-io leaf; char[] is a D wchar[] (R26: null is empty); not Readable, and
// read(CharBuffer) is not declared; synchronized (lock) is the Flint per-object monitor.
module flint.java.io.reader;

import flint.java.io.closeable : Closeable;
import flint.java.io.writer : Writer;

@safe:

/++
Java's `Reader`: an abstract source of UTF-16 code units (Java's `char`, a D `wchar`). Leaf of `flint:java-io`, not
re-exported by `flint.java.io` (which `flint:java` owns): import `flint.java.io.reader`.

A hand port: `Readable` and `read(CharBuffer)` stay deferred, as `Readable` is a `java.lang` type that names a
`java.nio` buffer (the compile-scope placement question), so the porter can't map the base. Subclasses implement
`read(wchar[], int, int)` and `close`; the others have Java's defaults. `skip` enters `lock`'s Flint monitor
(`enterSynchronized`, the one Java's `synchronized`, `wait` and `notify` ports share), the reader itself unless a
subclass passed another object.
+/
abstract class Reader : Closeable
{
    private enum int transferBufferSize = 8192;
    private enum int maxSkipBufferSize = 8192;
    private wchar[] skipBuffer;

    /// The object whose monitor guards this reader's operations (Java's protected `lock`).
    protected Object lock;

    /// A reader that synchronizes on itself.
    protected this() pure nothrow @nogc
    {
        lock = this;
    }

    /// A reader that synchronizes on `lock`. Throws `NullPointerException` for `null`.
    protected this(Object lock)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (lock is null)
            throw new NullPointerException;
        this.lock = lock;
    }

    /++
    A reader with nothing to read: `read` returns -1 (0 for an empty range), `ready` false, `skip` and `transferTo`
    0, until `close`, after which they throw `IOException` "Stream closed".
    +/
    static Reader nullReader()
    {
        return new NullReader;
    }

    /// The next code unit as 0..65535, waiting for one; -1 at the end.
    int read()
    {
        wchar[1] unit;
        if (read(unit[], 0, 1) == -1)
            return -1;
        return unit[0];
    }

    /// Read into all of `cbuf`: the count, or -1 at the end.
    int read(scope wchar[] cbuf)
    {
        return read(cbuf, 0, cast(int) cbuf.length);
    }

    /// Read up to `len` code units into `cbuf` from `off`, waiting for at least one: the count, or -1 at the end.
    abstract int read(scope wchar[] cbuf, int off, int len);

    /// Skip up to `n` code units, waiting as `read` does: the count skipped. Throws `IllegalArgumentException`
    /// "skip value is negative".
    long skip(long n)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (n < 0L)
            throw new IllegalArgumentException("skip value is negative");
        import flint.java.util.concurrent.locks.internal.monitor : enterSynchronized, exitSynchronized;

        enterSynchronized(lock);
        scope (exit)
            exitSynchronized(lock);
        return implSkip(n);
    }

    private long implSkip(long n)
    {
        const nn = cast(int)(n < maxSkipBufferSize ? n : maxSkipBufferSize);
        if (skipBuffer.length < nn)
            skipBuffer = new wchar[nn];
        long r = n;
        while (r > 0)
        {
            const nc = read(skipBuffer, 0, cast(int)(r < nn ? r : nn));
            if (nc == -1)
                break;
            r -= nc;
        }
        return n - r;
    }

    /// Whether a read won't block. The default is false.
    bool ready()
    {
        return false;
    }

    /// Whether `mark` is supported. The default is false.
    bool markSupported()
    {
        return false;
    }

    /// Mark the position. The default throws `IOException` "mark() not supported".
    void mark(int readAheadLimit)
    {
        import flint.java.io.ioexception : IOException;

        throw new IOException("mark() not supported");
    }

    /// Return to the mark. The default throws `IOException` "reset() not supported".
    void reset()
    {
        import flint.java.io.ioexception : IOException;

        throw new IOException("reset() not supported");
    }

    /// Close the reader.
    abstract void close();

    /++
    Read everything into `out_` (R19) in 8,192-unit chunks: the count, saturating at `long.max`. Throws
    `NullPointerException` ("out") for `null`. Flint's `Writer` writes UTF-8, so a surrogate pair split between
    chunks reaches it as two U+FFFD (R14).
    +/
    long transferTo(Writer out_)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (out_ is null)
            throw new NullPointerException("out");
        long transferred;
        auto buffer = new wchar[transferBufferSize];
        int nRead;
        while ((nRead = read(buffer, 0, transferBufferSize)) >= 0)
        {
            out_.write(buffer, 0, nRead);
            transferred = transferred > long.max - nRead ? long.max : transferred + nRead;
        }
        return transferred;
    }
}

// Reader.nullReader's anonymous class.
private final class NullReader : Reader
{
    private bool closed;

    alias read = Reader.read;

    private void ensureOpen()
    {
        import flint.java.io.ioexception : IOException;

        if (closed)
            throw new IOException("Stream closed");
    }

    override int read()
    {
        ensureOpen();
        return -1;
    }

    override int read(scope wchar[] cbuf, int off, int len)
    {
        checkFromIndexSize(off, len, cbuf.length);
        ensureOpen();
        return len == 0 ? 0 : -1;
    }

    override bool ready()
    {
        ensureOpen();
        return false;
    }

    override long skip(long n)
    {
        ensureOpen();
        return 0L;
    }

    override long transferTo(Writer out_)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (out_ is null)
            throw new NullPointerException;
        ensureOpen();
        return 0L;
    }

    override void close()
    {
        closed = true;
    }
}

/// Java's `Objects.checkFromIndexSize(off, len, length)`: `IndexOutOfBoundsException` "Range [off, off + len) out
/// of bounds for length length" unless `0 <= off <= off + len <= length`.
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
