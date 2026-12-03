/// Java SE 21 `java.io.OutputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : OutputStream` keeps working.
module flint.java.io.outputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.closeable : Closeable;
import flint.java.io.flushable : Flushable;
import flint.java.nio.charset : Charset, StandardCharsets;

@safe:

/// Java's `OutputStream`: a sink of bytes.
@CanonicalName("flint.java.io.OutputStream")
abstract class OutputStream : Closeable, Flushable
{
    /// Write one byte (the low 8 bits of `b`).
    abstract void write(int b);

    /// Write every byte of `b`.
    void write(scope const(ubyte)[] b)
    {
        // D slices can exceed the length representable by Java's int indices.
        for (; b.length > int.max; b = b[int.max .. $])
            write(b[0 .. int.max], 0, int.max);
        write(b, 0, cast(int) b.length);
    }

    /// Write `len` bytes of `b` from `off`.
    void write(scope const(ubyte)[] b, int off, int len)
    {
        foreach (value; b[off .. byteWriteEnd(b.length, off, len)])
            write(cast(byte) value);
    }

    /// Flush buffered bytes. The default does nothing.
    void flush()
    {
    }

    /// Release the stream. The default does nothing.
    void close()
    {
    }

    /// Flint-internal: the charset a wrapping `OutputStreamWriter` or `PrintWriter` inherits, as Java inherits a
    /// `PrintStream` sink's charset. A plain stream names the default, UTF-8.
    protected Charset charsetForWrapping() const pure nothrow @nogc
    {
        return StandardCharsets.UTF_8;
    }

    /// Flint-internal: a wrapped `PrintStream`'s error state, or -1 when the sink has none.
    protected int nestedStreamError()
    {
        return -1;
    }

    // The other `flint.java.io` leaves reach the two hooks above through these: a protected member is virtual but
    // visible only to subclasses outside its module, and a package one would not be virtual.
    package(flint.java.io) final Charset wrappingCharset() const pure nothrow @nogc
    {
        return charsetForWrapping();
    }

    /// ditto
    package(flint.java.io) final int wrappedStreamError()
    {
        return nestedStreamError();
    }
}

package(flint) size_t byteWriteEnd(size_t capacity, int offset, int count)
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

    if (offset < 0 || count < 0 || cast(size_t) offset > capacity || cast(size_t) count > capacity - offset)
        throw new IndexOutOfBoundsException;
    return cast(size_t) offset + count;
}
