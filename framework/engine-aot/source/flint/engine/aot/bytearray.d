/++
`jdk.internal.util.ByteArray`, the big-endian primitive reads and writes on a `byte[]` that the compiled `java.io`
streams use for their internal buffers (`DataInputStream`, `DataOutputStream`, `RandomAccessFile`,
`ObjectInputStream`, `ObjectOutputStream`, `ObjectStreamClass`; ADR-038 engines, engine bindings
`jdk.internal.util.ByteArray#getInt(byte[],int)` and its siblings). The JDK spells them as byte-array view
`VarHandle`s; here each is a shift-and-or that LDC folds into one load or store and a byte swap.

The results are Java's: `getFloat` and `getFloatRaw` both read the raw bits (`Float.intBitsToFloat`), `setFloat` and
`setDouble` collapse every NaN to the canonical one (`floatToIntBits`/`doubleToLongBits`), and the `Raw` setters keep
the payload. Every JDK caller passes its own buffer with room for the value; an offset outside the array is a
contract violation, which D's bounds check reports as a `RangeError`.

The D names carry a `byteArray` prefix, so no compiled class's own member of the Java name hides them. Every function
is `pure nothrow @nogc` and allocates nothing.
+/
module flint.engine.aot.bytearray;

import flint.engine.aot.floatbits : doubleToRawLongBits, floatToRawIntBits, intBitsToFloat, longBitsToDouble;

@safe:

/// `ByteArray.getBoolean(array, offset)`: any nonzero byte is true.
bool byteArrayGetBoolean(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return array[offset] != 0;
}

/// `ByteArray.getChar(array, offset)`.
wchar byteArrayGetChar(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return cast(wchar) read!ushort(array, offset);
}

/// `ByteArray.getShort(array, offset)`.
short byteArrayGetShort(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return cast(short) read!ushort(array, offset);
}

/// `ByteArray.getUnsignedShort(array, offset)`: 0 to 65535.
int byteArrayGetUnsignedShort(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return read!ushort(array, offset);
}

/// `ByteArray.getInt(array, offset)`.
int byteArrayGetInt(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return cast(int) read!uint(array, offset);
}

/// `ByteArray.getFloat(array, offset)` and `getFloatRaw`: the float of the raw bits.
float byteArrayGetFloat(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return intBitsToFloat(cast(int) read!uint(array, offset));
}

/// `ByteArray.getLong(array, offset)`.
long byteArrayGetLong(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return cast(long) read!ulong(array, offset);
}

/// `ByteArray.getDouble(array, offset)` and `getDoubleRaw`: the double of the raw bits.
double byteArrayGetDouble(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    return longBitsToDouble(cast(long) read!ulong(array, offset));
}

/// `ByteArray.setBoolean(array, offset, value)`: 1 or 0.
void byteArraySetBoolean(scope byte[] array, int offset, bool value) pure nothrow @nogc
{
    array[offset] = value ? 1 : 0;
}

/// `ByteArray.setChar(array, offset, value)`.
void byteArraySetChar(scope byte[] array, int offset, wchar value) pure nothrow @nogc
{
    write!ushort(array, offset, value);
}

/// `ByteArray.setShort(array, offset, value)`, and `setUnsignedShort`, which keeps the low 16 bits of an int.
void byteArraySetShort(scope byte[] array, int offset, int value) pure nothrow @nogc
{
    write!ushort(array, offset, cast(ushort) value);
}

/// `ByteArray.setInt(array, offset, value)`.
void byteArraySetInt(scope byte[] array, int offset, int value) pure nothrow @nogc
{
    write!uint(array, offset, cast(uint) value);
}

/// `ByteArray.setFloat(array, offset, value)`: every NaN as the canonical 0x7fc00000.
void byteArraySetFloat(scope byte[] array, int offset, float value) pure nothrow @nogc
{
    write!uint(array, offset, value != value ? 0x7FC0_0000 : cast(uint) floatToRawIntBits(value));
}

/// `ByteArray.setFloatRaw(array, offset, value)`: the raw bits, NaN payload kept.
void byteArraySetFloatRaw(scope byte[] array, int offset, float value) pure nothrow @nogc
{
    write!uint(array, offset, cast(uint) floatToRawIntBits(value));
}

/// `ByteArray.setLong(array, offset, value)`.
void byteArraySetLong(scope byte[] array, int offset, long value) pure nothrow @nogc
{
    write!ulong(array, offset, cast(ulong) value);
}

/// `ByteArray.setDouble(array, offset, value)`: every NaN as the canonical 0x7ff8000000000000.
void byteArraySetDouble(scope byte[] array, int offset, double value) pure nothrow @nogc
{
    write!ulong(array, offset, value != value ? 0x7FF8_0000_0000_0000UL : cast(ulong) doubleToRawLongBits(value));
}

/// `ByteArray.setDoubleRaw(array, offset, value)`: the raw bits, NaN payload kept.
void byteArraySetDoubleRaw(scope byte[] array, int offset, double value) pure nothrow @nogc
{
    write!ulong(array, offset, cast(ulong) doubleToRawLongBits(value));
}

// The value of T.sizeof bytes at offset, most significant first. One bounds check covers the whole range.
private T read(T)(scope const(byte)[] array, int offset) pure nothrow @nogc
{
    const bytes = array[offset .. offset + T.sizeof];
    T value = 0;
    static foreach (i; 0 .. T.sizeof)
        value = cast(T)((value << 8) | cast(ubyte) bytes[i]);
    return value;
}

private void write(T)(scope byte[] array, int offset, T value) pure nothrow @nogc
{
    auto bytes = array[offset .. offset + T.sizeof];
    static foreach (i; 0 .. T.sizeof)
        bytes[i] = cast(byte)(value >>> (8 * (T.sizeof - 1 - i)));
}

unittest
{
    // Temurin 21: ByteArray on a 16-byte buffer, big-endian, at offset 0 and at an unaligned offset.
    byte[16] b;
    byteArraySetInt(b[], 1, 0x01020304);
    assert(b[0 .. 6] == [0, 1, 2, 3, 4, 0]);
    assert(byteArrayGetInt(b[], 1) == 0x01020304 && byteArrayGetShort(b[], 2) == 0x0203);
    byteArraySetLong(b[], 3, long.min + 0x0102);
    assert(byteArrayGetLong(b[], 3) == long.min + 0x0102 && b[3] == byte.min && b[10] == 0x02);
    byteArraySetShort(b[], 0, -2);
    assert(byteArrayGetShort(b[], 0) == -2 && byteArrayGetUnsignedShort(b[], 0) == 65_534);
    assert(byteArrayGetChar(b[], 0) == '￾');
    byteArraySetShort(b[], 0, 0x1_2345); // setUnsignedShort keeps the low 16 bits
    assert(byteArrayGetUnsignedShort(b[], 0) == 0x2345);
    byteArraySetChar(b[], 14, 'A');
    assert(b[14] == 0 && b[15] == 65);
    byteArraySetBoolean(b[], 15, true);
    assert(b[15] == 1 && byteArrayGetBoolean(b[], 15));
    b[15] = -7;
    assert(byteArrayGetBoolean(b[], 15));
}

unittest
{
    // Floating values: the raw setters keep a NaN's payload, the others write the canonical NaN.
    import flint.engine.aot.floatbits : intBitsToFloat, longBitsToDouble;

    byte[8] b;
    byteArraySetDouble(b[], 0, 1.5);
    assert(byteArrayGetDouble(b[], 0) == 1.5 && b[0] == 0x3F && b[1] == cast(byte) 0xF8);
    const nan = longBitsToDouble(0x7FF0_0000_0000_0001L);
    byteArraySetDouble(b[], 0, nan);
    assert(byteArrayGetLong(b[], 0) == 0x7FF8_0000_0000_0000L);
    byteArraySetDoubleRaw(b[], 0, nan);
    assert(byteArrayGetLong(b[], 0) == 0x7FF0_0000_0000_0001L);
    const fnan = intBitsToFloat(0x7F80_0001);
    byteArraySetFloat(b[], 4, fnan);
    assert(byteArrayGetInt(b[], 4) == 0x7FC0_0000);
    byteArraySetFloatRaw(b[], 4, fnan);
    assert(byteArrayGetInt(b[], 4) == 0x7F80_0001);
    byteArraySetFloat(b[], 0, -0.0f);
    assert(byteArrayGetInt(b[], 0) == int.min && byteArrayGetFloat(b[], 0) == 0 && 1 / byteArrayGetFloat(b[], 0) < 0);
}
