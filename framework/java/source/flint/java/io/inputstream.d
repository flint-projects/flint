/// Java SE 21 `java.io.InputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : InputStream` keeps working.
module flint.java.io.inputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.closeable : Closeable;
import flint.java.io.internal.checks : checkReadRange;
import flint.java.io.ioexception : IOException;
import flint.java.io.outputstream : OutputStream;

@safe:

/// Java's `InputStream`: a source of bytes.
@CanonicalName("flint.java.io.InputStream")
abstract class InputStream : Closeable
{
    /// The next byte as 0..255, or -1 at the end.
    abstract int read();

    /// Read up to `buffer.length` bytes; the count read, or -1 at the end.
    int read(scope ubyte[] buffer)
    {
        const length = buffer.length > int.max ? int.max : cast(int) buffer.length;
        return read(buffer, 0, length);
    }

    /// Read into the requested region. A checked I/O failure after progress leaves a partial read.
    int read(scope ubyte[] buffer, int offset, int length)
    {
        checkReadRange(buffer.length, offset, length);
        if (length == 0)
            return 0;

        const first = read();
        if (first < 0)
            return -1;
        buffer[offset] = cast(ubyte) first;
        int count = 1;
        try
        {
            while (count < length)
            {
                const next = read();
                if (next < 0)
                    break;
                buffer[cast(size_t) offset + count] = cast(ubyte) next;
                ++count;
            }
        }
        catch (IOException)
        {
            // Java's default ranged read suppresses a checked failure after the first byte.
        }
        return count;
    }

    /// Read up to `length` bytes into a new array; stops at the end of the stream.
    /// A negative length is rejected before any read.
    ubyte[] readNBytes(int length)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (length < 0)
            throw new IllegalArgumentException("len < 0");
        enum chunkSize = 8192;
        ubyte[chunkSize] chunk;
        ubyte[] result;
        int remaining = length;
        while (remaining > 0)
        {
            const wanted = remaining < chunkSize ? remaining : chunkSize;
            const count = read(chunk[0 .. wanted]);
            if (count <= 0)
                break;
            result ~= chunk[0 .. count];
            remaining -= count;
        }
        return result;
    }

    /// Read until `length` bytes fill `buffer[offset .. offset + length]` or the stream ends.
    /// The count read is returned; zero means the stream was already at its end.
    int readNBytes(scope ubyte[] buffer, int offset, int length)
    {
        checkReadRange(buffer.length, offset, length);
        int total;
        while (total < length)
        {
            const count = read(buffer, offset + total, length - total);
            if (count <= 0)
                break;
            total += count;
        }
        return total;
    }

    /// Consume at most the requested bytes, returning the actual count.
    /// A ranged reader that makes no progress ends the skip.
    long skip(long count)
    {
        if (count <= 0)
            return 0;
        enum maxSkipBufferSize = 2048;
        const capacity = count < maxSkipBufferSize ? cast(int) count : maxSkipBufferSize;
        auto scratch = new ubyte[capacity];
        long skipped;
        while (skipped < count)
        {
            const remaining = count - skipped;
            const wanted = remaining < capacity ? cast(int) remaining : capacity;
            const consumed = read(scratch, 0, wanted);
            if (consumed <= 0)
                break;
            skipped += consumed;
        }
        return skipped;
    }

    /// Every remaining byte.
    ubyte[] readAllBytes()
    {
        ubyte[] result;
        ubyte[4096] chunk;
        for (;;)
        {
            const n = read(chunk[]);
            if (n < 0)
                return result;
            result ~= chunk[0 .. n];
        }
    }

    /// Copy every remaining byte to `target`, returning the count copied. Both streams stay open.
    long transferTo(OutputStream target)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (target is null)
            throw new NullPointerException("out");
        enum chunkSize = 8192;
        ubyte[chunkSize] chunk;
        long transferred;
        for (;;)
        {
            const count = read(chunk[]);
            if (count < 0)
                break;
            target.write(chunk[0 .. count], 0, count);
            transferred += count;
        }
        return transferred;
    }

    /// How many bytes can be read without blocking. The default is zero.
    int available()
    {
        return 0;
    }

    /// Mark the current position. The default does nothing.
    void mark(int readLimit)
    {
    }

    /// Whether mark and reset are supported. The default is false.
    bool markSupported()
    {
        return false;
    }

    /// Return to the last mark. The default throws because marks are unsupported.
    void reset()
    {
        throw new IOException("mark/reset not supported");
    }

    /// Release the stream. The default does nothing.
    void close()
    {
    }
}
