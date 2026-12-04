/// Java SE 21 `java.io.BufferedOutputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : BufferedOutputStream` keeps working.
module flint.java.io.bufferedoutputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.filteroutputstream : FilterOutputStream;
import flint.java.io.internal.checks : copyRange;
import flint.java.io.outputstream : byteWriteEnd, OutputStream;

@safe:

/// Java's `BufferedOutputStream`: buffered writes to a wrapped stream.
@CanonicalName("flint.java.io.BufferedOutputStream")
class BufferedOutputStream : FilterOutputStream
{
    private enum int defaultInitialBufferSize = 512;
    private enum int defaultMaxBufferSize = 8192;

    /// The internal buffer.
    protected ubyte[] buf;

    /// The number of valid bytes in the buffer.
    protected int count;

    private int maxBufSize;

    /// Wrap `output` with the default buffer size.
    this(OutputStream output)
    {
        this(output, defaultMaxBufferSize, defaultMaxBufferSize);
    }

    /// Wrap `output` with a buffer of `size` bytes.
    this(OutputStream output, int size)
    {
        this(output, size, size);
    }

    private this(OutputStream output, int initialSize, int maxSize)
    {
        super(output);
        if (initialSize <= 0)
        {
            import flint.java.lang.illegalargumentexception : IllegalArgumentException;

            throw new IllegalArgumentException("Buffer size <= 0");
        }
        buf = new ubyte[initialSize];
        maxBufSize = maxSize;
    }

    alias write = FilterOutputStream.write;

    private void flushBuffer()
    {
        if (count > 0)
        {
            out_.write(buf, 0, count);
            count = 0;
        }
    }

    private void growIfNeeded(int length)
    {
        int neededSize = count + length + 1;
        if (neededSize < 0)
            neededSize = int.max;
        const bufSize = cast(int) buf.length;
        if (neededSize > bufSize && bufSize < maxBufSize)
        {
            const newSize = neededSize < maxBufSize ? neededSize : maxBufSize;
            ubyte[] grown = new ubyte[newSize];
            copyRange(grown, 0, buf, 0, buf.length);
            buf = grown;
        }
    }

    /// Buffer one byte, flushing the buffer first when it is full.
    override void write(int value)
    {
        growIfNeeded(1);
        if (count >= buf.length)
            flushBuffer();
        buf[count++] = cast(ubyte) value;
    }

    /// Buffer bytes, or pass a large write straight through after flushing.
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        if (len >= maxBufSize)
        {
            flushBuffer();
            out_.write(b, off, len);
            return;
        }
        growIfNeeded(len);
        if (len > cast(int)(buf.length - count))
            flushBuffer();
        byteWriteEnd(b.length, off, len);
        copyRange(buf, count, b, off, len);
        count += len;
    }

    /// Flush the buffer, then the wrapped stream.
    override void flush()
    {
        flushBuffer();
        out_.flush();
    }
}
