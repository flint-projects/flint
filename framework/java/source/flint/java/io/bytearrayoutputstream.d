/// Java SE 21 `java.io.ByteArrayOutputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : ByteArrayOutputStream` keeps working.
module flint.java.io.bytearrayoutputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.internal.checks : copyRange;
import flint.java.io.outputstream : byteWriteEnd, OutputStream;

@safe:

/// An `OutputStream` collecting bytes in memory.
@CanonicalName("flint.java.io.ByteArrayOutputStream")
class ByteArrayOutputStream : OutputStream
{
    /// Java's `buf`: the capacity buffer. A D `ubyte` slice under R26.
    protected ubyte[] buf;

    /// The number of valid bytes in `buf`.
    protected int count;

    alias write = OutputStream.write;

    /// A stream with the default 32-byte capacity.
    this()
    {
        this(32);
    }

    /// A stream with `size` bytes of initial capacity.
    this(int size)
    {
        if (size < 0)
        {
            import flint.java.lang.illegalargumentexception : IllegalArgumentException;

            throw new IllegalArgumentException(negativeSizeMessage(size));
        }
        buf = new ubyte[size];
    }

    private void ensureCapacity(int minimum)
    {
        const oldCapacity = cast(int) buf.length;
        const minimumGrowth = minimum - oldCapacity;
        if (minimumGrowth <= 0)
            return;
        const growth = minimumGrowth > oldCapacity ? minimumGrowth : oldCapacity;
        ubyte[] grown = new ubyte[oldCapacity + growth];
        copyRange(grown, 0, buf, 0, buf.length);
        buf = grown;
    }

    override void write(int b)
    {
        ensureCapacity(count + 1);
        buf[count] = cast(ubyte) b;
        count += 1;
    }

    override void write(scope const(ubyte)[] b, int off, int len)
    {
        byteWriteEnd(b.length, off, len);
        ensureCapacity(count + len);
        copyRange(buf, count, b, off, len);
        count += len;
    }

    /// Write every byte of `b`.
    void writeBytes(scope const(ubyte)[] b)
    {
        write(b, 0, cast(int) b.length);
    }

    /// Write the accumulated bytes to `out` without clearing them.
    void writeTo(OutputStream target)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (target is null)
            throw new NullPointerException("out");
        target.write(buf[0 .. count].dup);
    }

    /// A copy of the bytes written.
    ubyte[] toByteArray() const pure
    {
        return buf[0 .. count].dup;
    }

    /// How many bytes were written.
    int size() const pure nothrow @nogc
    {
        return count;
    }

    /// Discard the bytes written, keeping the capacity.
    void reset() pure nothrow @nogc
    {
        count = 0;
    }

    /// The bytes decoded as UTF-8 text, each malformed sequence replaced with U+FFFD.
    override string toString() const
    {
        import flint.engine.aot.text : decodeUtf8, isValidUtf8;

        const bytes = cast(const(char)[]) buf[0 .. count];
        if (isValidUtf8(bytes))
            return bytes.idup;
        char[] text;
        size_t i;
        while (i < bytes.length)
        {
            const start = i;
            const codePoint = decodeUtf8(bytes, i);
            if (codePoint == 0xFFFD && bytes[start .. i] != "\xEF\xBF\xBD")
                text ~= "\xEF\xBF\xBD";
            else
                text ~= bytes[start .. i];
        }
        return text.idup;
    }
}

private string negativeSizeMessage(int size)
{
    char[12] digits;
    size_t start = digits.length;
    auto value = -cast(long) size;
    do
    {
        digits[--start] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value != 0);
    digits[--start] = '-';
    return ("Negative initial size: " ~ digits[start .. $]).idup;
}
