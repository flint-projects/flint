/// Java SE 21 `java.io.DataInputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : DataInputStream` keeps working.
module flint.java.io.datainputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.datainput : DataInput;
import flint.java.io.eofexception : EOFException;
import flint.java.io.filterinputstream : FilterInputStream;
import flint.java.io.inputstream : InputStream;
import flint.java.io.internal.checks : checkReadRange, copyRange;
import flint.java.io.internal.text : putCodePoint;
import flint.java.io.pushbackinputstream : PushbackInputStream;
import flint.java.io.utfdataformatexception : UTFDataFormatException;

@safe:

private int readIntBits(scope const(ubyte)[] buffer, int offset) pure nothrow @nogc
{
    return (cast(int) buffer[offset] << 24) | (cast(int) buffer[offset + 1] << 16) | (
            cast(int) buffer[offset + 2] << 8) | cast(int) buffer[offset + 3];
}

private long readLongBits(scope const(ubyte)[] buffer, int offset) pure nothrow @nogc
{
    return (cast(long) buffer[offset] << 56) | (cast(long) buffer[offset + 1] << 48) | (
            cast(long) buffer[offset + 2] << 40) | (cast(long) buffer[offset + 3] << 32) | (
            cast(long) buffer[offset + 4] << 24) | (cast(long) buffer[offset + 5] << 16) | (
            cast(long) buffer[offset + 6] << 8) | cast(long) buffer[offset + 7];
}

/// Java's `DataInputStream`: primitive values read in Java's portable form.
@CanonicalName("flint.java.io.DataInputStream")
class DataInputStream : FilterInputStream, DataInput
{
    private ubyte[8] readBuffer;
    private PushbackInputStream readLinePushback;

    /// Wrap `input`.
    this(InputStream input)
    {
        super(input);
    }

    alias read = FilterInputStream.read;

    /// Read every byte of `b` through the wrapped stream.
    override final int read(scope ubyte[] b)
    {
        return in_.read(b);
    }

    /// Read a range through the wrapped stream.
    override final int read(scope ubyte[] b, int off, int len)
    {
        return in_.read(b, off, len);
    }

    /// Read `b.length` bytes or fail at the end of the stream.
    final void readFully(scope ubyte[] b)
    {
        readFully(b, 0, cast(int) b.length);
    }

    /// Read `len` bytes from `off` or fail at the end of the stream.
    final void readFully(scope ubyte[] b, int off, int len)
    {
        checkReadRange(b.length, off, len);
        int n = 0;
        while (n < len)
        {
            const count = in_.read(b, off + n, len - n);
            if (count < 0)
                throw new EOFException;
            n += count;
        }
    }

    /// Skip `n` bytes, returning the count actually skipped.
    final int skipBytes(int n)
    {
        int total;
        int cur;
        while (total < n && (cur = cast(int) in_.skip(n - total)) > 0)
            total += cur;
        return total;
    }

    /// Read a boolean.
    final bool readBoolean()
    {
        return readUnsignedByte() != 0;
    }

    /// Read a signed byte.
    final byte readByte()
    {
        return cast(byte) readUnsignedByte();
    }

    /// Read an unsigned byte as 0..255.
    final int readUnsignedByte()
    {
        const ch = in_.read();
        if (ch < 0)
            throw new EOFException;
        return ch;
    }

    /// Read a signed short.
    final short readShort()
    {
        readFully(readBuffer, 0, 2);
        return cast(short)((cast(int) readBuffer[0] << 8) | cast(int) readBuffer[1]);
    }

    /// Read an unsigned short as 0..65535.
    final int readUnsignedShort()
    {
        readFully(readBuffer, 0, 2);
        return (cast(int) readBuffer[0] << 8) | cast(int) readBuffer[1];
    }

    /// Read a UTF-16 code unit.
    final wchar readChar()
    {
        readFully(readBuffer, 0, 2);
        return cast(wchar)((cast(int) readBuffer[0] << 8) | cast(int) readBuffer[1]);
    }

    /// Read an int.
    final int readInt()
    {
        readFully(readBuffer, 0, 4);
        return readIntBits(readBuffer, 0);
    }

    /// Read a long.
    final long readLong()
    {
        readFully(readBuffer, 0, 8);
        return readLongBits(readBuffer, 0);
    }

    /// Read a float.
    final float readFloat()
    {
        readFully(readBuffer, 0, 4);
        union Bits
        {
            int i;
            float f;
        }

        Bits bits;
        bits.i = readIntBits(readBuffer, 0);
        return bits.f;
    }

    /// Read a double.
    final double readDouble()
    {
        readFully(readBuffer, 0, 8);
        union Bits
        {
            long l;
            double d;
        }

        Bits bits;
        bits.l = readLongBits(readBuffer, 0);
        return bits.d;
    }

    /// Read a line of text; each byte becomes one UTF-16 code unit, as Java does.
    final string readLine()
    {
        ubyte[] line;
        size_t used;
        int c;
        loop: for (;;)
        {
            c = in_.read();
            switch (c)
            {
            case -1:
            case '\n':
                break loop;
            case '\r':
                const c2 = in_.read();
                if (c2 != '\n' && c2 != -1)
                {
                    PushbackInputStream pushback = readLinePushback;
                    if (pushback is null)
                    {
                        pushback = new PushbackInputStream(in_);
                        in_ = pushback;
                        readLinePushback = pushback;
                    }
                    pushback.unread(c2);
                }
                break loop;
            default:
                if (used == line.length)
                {
                    const grownLength = line.length ? line.length * 2 : 128;
                    ubyte[] grown = new ubyte[grownLength];
                    if (line.length)
                        copyRange(grown, 0, line, 0, line.length);
                    line = grown;
                }
                line[used++] = cast(ubyte) c;
                break;
            }
        }
        if (c == -1 && used == 0)
            return null;
        return latin1String(line[0 .. used]);
    }

    private static string latin1String(scope const(ubyte)[] bytes)
    {
        size_t length;
        foreach (b; bytes)
            length += b < 0x80 ? 1 : 2;
        char[] result = new char[length];
        size_t index;
        foreach (b; bytes)
        {
            if (b < 0x80)
                result[index++] = cast(char) b;
            else
            {
                result[index++] = cast(char)(0xC0 | (b >> 6));
                result[index++] = cast(char)(0x80 | (b & 0x3F));
            }
        }
        return result.idup;
    }

    /// Read modified UTF-8 with a two-byte length prefix.
    final string readUTF()
    {
        return readUTF(this);
    }

    /// Read modified UTF-8 from `input`.
    static string readUTF(DataInput input)
    {
        const utflen = input.readUnsignedShort();
        ubyte[256] stackBytes;
        char[768] stackChars;
        ubyte[] bytes = stackBytes[];
        char[] output = stackChars[];
        if (utflen > stackBytes.length)
            bytes = new ubyte[utflen];
        if (cast(size_t) utflen * 3 > stackChars.length)
            output = new char[utflen * 3];
        input.readFully(bytes, 0, utflen);

        size_t count;
        size_t used;
        while (count < utflen)
        {
            const c = bytes[count] & 0xFF;
            if (c > 127)
                break;
            ++count;
            output[used++] = cast(char) c;
        }
        while (count < utflen)
            count = decodeUnit(bytes, count, utflen, output, used);
        return output[0 .. used].idup;
    }

    private static size_t decodeUnit(scope const(ubyte)[] bytes, size_t count, size_t utflen,
            scope char[] output, ref size_t used)
    {
        const c = bytes[count] & 0xFF;
        if (c < 0x80)
        {
            output[used++] = cast(char) c;
            return count + 1;
        }
        if ((c & 0xE0) == 0xC0)
            return decodeTwoByte(bytes, count, utflen, output, used, c);
        if ((c & 0xF0) == 0xE0)
            return decodeThreeByte(bytes, count, utflen, output, used, c);
        throw malformedAt(count);
    }

    private static size_t decodeTwoByte(scope const(ubyte)[] bytes, size_t count, size_t utflen,
            scope char[] output, ref size_t used, int c)
    {
        count += 2;
        if (count > utflen)
            throw partialCharacter();
        const char2 = bytes[count - 1];
        if ((char2 & 0xC0) != 0x80)
            throw malformedAt(count);
        putCodePoint(output, used, ((c & 0x1F) << 6) | (char2 & 0x3F));
        return count;
    }

    private static size_t decodeThreeByte(scope const(ubyte)[] bytes, size_t count, size_t utflen,
            scope char[] output, ref size_t used, int c)
    {
        count += 3;
        if (count > utflen)
            throw partialCharacter();
        const char2 = bytes[count - 2];
        const char3 = bytes[count - 1];
        if (((char2 & 0xC0) != 0x80) || ((char3 & 0xC0) != 0x80))
            throw malformedAt(count - 1);
        const unit = ((c & 0x0F) << 12) | ((char2 & 0x3F) << 6) | (char3 & 0x3F);
        int low;
        if (unit >= 0xD800 && unit <= 0xDBFF && lowSurrogateAt(bytes, count, utflen, low))
        {
            putCodePoint(output, used, 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00));
            return count + 3;
        }
        putCodePoint(output, used, unit);
        return count;
    }

    private static bool lowSurrogateAt(scope const(ubyte)[] bytes, size_t count, size_t utflen, out int low)
    {
        if (count + 3 > utflen)
            return false;
        const c = bytes[count] & 0xFF;
        if ((c & 0xF0) != 0xE0)
            return false;
        const char2 = bytes[count + 1];
        const char3 = bytes[count + 2];
        if (((char2 & 0xC0) != 0x80) || ((char3 & 0xC0) != 0x80))
            return false;
        low = ((c & 0x0F) << 12) | ((char2 & 0x3F) << 6) | (char3 & 0x3F);
        return low >= 0xDC00 && low <= 0xDFFF;
    }

    private static UTFDataFormatException partialCharacter() pure nothrow
    {
        return new UTFDataFormatException("malformed input: partial character at end");
    }

    private static UTFDataFormatException malformedAt(size_t offset) pure nothrow
    {
        import flint.engine.aot.text : decimal;

        return new UTFDataFormatException("malformed input around byte " ~ decimal(offset));
    }
}
