/// Java SE 21 `java.io.ByteArrayInputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : ByteArrayInputStream` keeps working.
module flint.java.io.bytearrayinputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.inputstream : InputStream;
import flint.java.io.internal.checks : checkReadRange, copyRange;
import flint.java.io.outputstream : OutputStream;

@safe:

/// An `InputStream` over bytes in memory.
@CanonicalName("flint.java.io.ByteArrayInputStream")
class ByteArrayInputStream : InputStream
{
    private enum int maxTransferSize = 128 * 1024;

    /// Java's `buf`: the caller's bytes, not copied. A D `const(ubyte)` slice under R26.
    protected const(ubyte)[] buf;

    /// The index of the next byte to read.
    protected int pos;

    /// The mark index; `reset` returns here. Zero before any mark or a plain constructor.
    /// Java names it `mark`, which D cannot share with the `mark(int)` method.
    protected int markpos;

    /// One past the last readable byte.
    protected int count;

    alias read = InputStream.read;
    alias readNBytes = InputStream.readNBytes;

    /// Read from `bytes`, which the stream does not copy.
    this(const(ubyte)[] bytes) pure nothrow @nogc
    {
        buf = bytes;
        count = cast(int) bytes.length;
    }

    /// Read at most `length` bytes from `bytes` starting at `offset`.
    this(const(ubyte)[] bytes, int offset, int length) pure nothrow @nogc
    {
        buf = bytes;
        pos = offset;
        const end = offset + length;
        count = end < cast(int) bytes.length ? end : cast(int) bytes.length;
        markpos = offset;
    }

    override int read()
    {
        return pos < count ? (buf[pos++] & 0xff) : -1;
    }

    override int read(scope ubyte[] buffer, int offset, int length)
    {
        checkReadRange(buffer.length, offset, length);
        if (pos >= count)
            return -1;
        const available = count - pos;
        if (length > available)
            length = available;
        if (length <= 0)
            return 0;
        copyRange(buffer, offset, buf, pos, length);
        pos += length;
        return length;
    }

    override ubyte[] readAllBytes()
    {
        auto result = buf[pos .. count].dup;
        pos = count;
        return result;
    }

    override int readNBytes(scope ubyte[] buffer, int offset, int length)
    {
        const n = read(buffer, offset, length);
        return n == -1 ? 0 : n;
    }

    /// Copy the remaining bytes to `target` but keep this stream open.
    override long transferTo(OutputStream target)
    {
        const remaining = count - pos;
        if (remaining > 0)
        {
            import flint.java.lang.nullpointerexception : NullPointerException;

            if (target is null)
                throw new NullPointerException("out");
            int written;
            while (written < remaining)
            {
                const chunk = remaining - written < maxTransferSize ? remaining - written : maxTransferSize;
                target.write(buf, pos, chunk);
                pos += chunk;
                written += chunk;
            }
        }
        return remaining;
    }

    override long skip(long amount) pure nothrow @nogc
    {
        long skipped = count - pos;
        if (amount < skipped)
            skipped = amount < 0 ? 0 : amount;
        pos += cast(int) skipped;
        return skipped;
    }

    /// How many bytes remain.
    override int available() pure nothrow @nogc
    {
        return count - pos;
    }

    /// A byte-array source always supports mark and reset.
    override bool markSupported() pure nothrow @nogc
    {
        return true;
    }

    /// Record the current position; the read-ahead limit has no meaning here.
    override void mark(int)
    {
        markpos = pos;
    }

    /// Return to the last mark, initially zero or the ranged constructor's offset.
    override void reset() pure nothrow @nogc
    {
        pos = markpos;
    }
}
