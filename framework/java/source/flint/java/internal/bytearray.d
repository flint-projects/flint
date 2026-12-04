/++
`jdk.internal.util.ByteArray`, the big-endian primitive reads and writes on a `byte[]` that the compiled `java.io`
streams use for their internal buffers (`DataInputStream`, `DataOutputStream`, `RandomAccessFile`,
`ObjectInputStream`, `ObjectOutputStream`, `ObjectStreamClass`; ADR-038 engines, engine bindings
`jdk.internal.util.ByteArray#getInt(byte[],int)` and its siblings). The JDK spells them as byte-array view
`VarHandle`s; here each is one bounds check and a shift-and-or that LDC folds into one load or store and a byte
swap.

The values are Java's: `getFloat` and `getFloatRaw` both read the raw bits (`Float.intBitsToFloat`), `setFloat` and
`setDouble` collapse every NaN to the canonical one (`floatToIntBits`/`doubleToLongBits`), and the `Raw` setters keep
the payload.

The failures are Java's too, class and message as Temurin 21 gives them, so the binding's `throws` rows and the
compiled tree's boundary (CL60) hand compiled code the compiled class:
- a view access (char, short, int, float, long, double) checks the offset against `length - size + 1`, as the
  view `VarHandle` does: `ArrayIndexOutOfBoundsException` "Index 6 out of bounds for length 5" (the length is
  negative when the array is shorter than the value);
- a boolean access is a plain element access: "Index 5 out of bounds for length 2";
- a null array is `NullPointerException` with the JVM's helpful message: `Cannot read the array length because
  "ba" is null` for a view, `Cannot load from byte/boolean array because "array" is null` (or `store to`) for a
  boolean. D can't tell Java's `new byte[0]` from null (both are an empty slice with a null pointer, R26); every JDK
  caller passes its own nonempty buffer, and the case that occurs, a stream whose buffer field is null (an object
  made without its constructor), is the null one.

The D names carry a `byteArray` prefix, so no compiled class's own member of the Java name hides them. Every function
is `pure`, allocates only the exception it throws, and keeps its throw out of line.
+/
module flint.java.internal.bytearray;

import flint.engine.aot.floatbits : doubleToRawLongBits, floatToRawIntBits, intBitsToFloat, longBitsToDouble;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.internal.arrays : arrayIndexOutOfBounds;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

/// `ByteArray.getBoolean(array, offset)`: any nonzero byte is true.
bool byteArrayGetBoolean(scope const(byte)[] array, int offset) pure
{
    if (cast(uint) offset >= array.length)
        elementFailure(array.length, offset, "load from");
    return array[offset] != 0;
}

/// `ByteArray.getChar(array, offset)`.
wchar byteArrayGetChar(scope const(byte)[] array, int offset) pure
{
    return cast(wchar) read!ushort(array, offset);
}

/// `ByteArray.getShort(array, offset)`.
short byteArrayGetShort(scope const(byte)[] array, int offset) pure
{
    return cast(short) read!ushort(array, offset);
}

/// `ByteArray.getUnsignedShort(array, offset)`: 0 to 65535.
int byteArrayGetUnsignedShort(scope const(byte)[] array, int offset) pure
{
    return read!ushort(array, offset);
}

/// `ByteArray.getInt(array, offset)`.
int byteArrayGetInt(scope const(byte)[] array, int offset) pure
{
    return cast(int) read!uint(array, offset);
}

/// `ByteArray.getFloat(array, offset)` and `getFloatRaw`: the float of the raw bits.
float byteArrayGetFloat(scope const(byte)[] array, int offset) pure
{
    return intBitsToFloat(cast(int) read!uint(array, offset));
}

/// `ByteArray.getLong(array, offset)`.
long byteArrayGetLong(scope const(byte)[] array, int offset) pure
{
    return cast(long) read!ulong(array, offset);
}

/// `ByteArray.getDouble(array, offset)` and `getDoubleRaw`: the double of the raw bits.
double byteArrayGetDouble(scope const(byte)[] array, int offset) pure
{
    return longBitsToDouble(cast(long) read!ulong(array, offset));
}

/// `ByteArray.setBoolean(array, offset, value)`: 1 or 0.
void byteArraySetBoolean(scope byte[] array, int offset, bool value) pure
{
    if (cast(uint) offset >= array.length)
        elementFailure(array.length, offset, "store to");
    array[offset] = value ? 1 : 0;
}

/// `ByteArray.setChar(array, offset, value)`.
void byteArraySetChar(scope byte[] array, int offset, wchar value) pure
{
    write!ushort(array, offset, value);
}

/// `ByteArray.setShort(array, offset, value)`, and `setUnsignedShort`, which keeps the low 16 bits of an int.
void byteArraySetShort(scope byte[] array, int offset, int value) pure
{
    write!ushort(array, offset, cast(ushort) value);
}

/// `ByteArray.setInt(array, offset, value)`.
void byteArraySetInt(scope byte[] array, int offset, int value) pure
{
    write!uint(array, offset, cast(uint) value);
}

/// `ByteArray.setFloat(array, offset, value)`: every NaN as the canonical 0x7fc00000.
void byteArraySetFloat(scope byte[] array, int offset, float value) pure
{
    write!uint(array, offset, value != value ? 0x7FC0_0000 : cast(uint) floatToRawIntBits(value));
}

/// `ByteArray.setFloatRaw(array, offset, value)`: the raw bits, NaN payload kept.
void byteArraySetFloatRaw(scope byte[] array, int offset, float value) pure
{
    write!uint(array, offset, cast(uint) floatToRawIntBits(value));
}

/// `ByteArray.setLong(array, offset, value)`.
void byteArraySetLong(scope byte[] array, int offset, long value) pure
{
    write!ulong(array, offset, cast(ulong) value);
}

/// `ByteArray.setDouble(array, offset, value)`: every NaN as the canonical 0x7ff8000000000000.
void byteArraySetDouble(scope byte[] array, int offset, double value) pure
{
    write!ulong(array, offset, value != value ? 0x7FF8_0000_0000_0000UL : cast(ulong) doubleToRawLongBits(value));
}

/// `ByteArray.setDoubleRaw(array, offset, value)`: the raw bits, NaN payload kept.
void byteArraySetDoubleRaw(scope byte[] array, int offset, double value) pure
{
    write!ulong(array, offset, cast(ulong) doubleToRawLongBits(value));
}

// The value of T.sizeof bytes at offset, most significant first, after the view handle's check.
private T read(T)(scope const(byte)[] array, int offset) pure
{
    if (!fits(array.length, offset, T.sizeof))
        viewFailure(array.length, offset, T.sizeof);
    const bytes = array[offset .. offset + T.sizeof];
    T value = 0;
    static foreach (i; 0 .. T.sizeof)
        value = cast(T)((value << 8) | cast(ubyte) bytes[i]);
    return value;
}

private void write(T)(scope byte[] array, int offset, T value) pure
{
    if (!fits(array.length, offset, T.sizeof))
        viewFailure(array.length, offset, T.sizeof);
    auto bytes = array[offset .. offset + T.sizeof];
    static foreach (i; 0 .. T.sizeof)
        bytes[i] = cast(byte)(value >>> (8 * (T.sizeof - 1 - i)));
}

// Whether size bytes at offset lie inside the array (offset 0 to length - size).
private bool fits(size_t length, int offset, size_t size) pure nothrow @nogc
{
    return offset >= 0 && cast(size_t) offset + size <= length;
}

// The view VarHandle's failure: Objects.requireNonNull's helpful NPE, or Preconditions.checkIndex(offset,
// length - size + 1) with Preconditions.AIOOBE_FORMATTER.
pragma(inline, false) private noreturn viewFailure(size_t length, int offset, size_t size) pure
{
    if (length == 0)
        throw new NullPointerException(`Cannot read the array length because "ba" is null`);
    throw arrayIndexOutOfBounds(offset, cast(int) length - cast(int) size + 1);
}

// baload/bastore's failure on ByteArray's `array` parameter.
pragma(inline, false) private noreturn elementFailure(size_t length, int offset, string access) pure
{
    if (length == 0)
        throw new NullPointerException("Cannot " ~ access ~ ` byte/boolean array because "array" is null`);
    throw arrayIndexOutOfBounds(offset, cast(int) length);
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
    byteArraySetLong(b[], 8, 1); // the last offset a long fits at
    assert(byteArrayGetLong(b[], 8) == 1);
}

unittest
{
    // Floating values: the raw setters keep a NaN's payload, the others write the canonical NaN.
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

version (unittest) private void throws(E)(scope void delegate() @safe call, string message)
{
    try
    {
        call();
    }
    catch (E e)
    {
        assert(typeid(e) is typeid(E), typeid(e).name);
        assert(e.msg == message, e.msg);
        return;
    }
    assert(false, "nothing thrown: " ~ message);
}

unittest
{
    // Temurin 21's exceptions, class and message, for every failing shape (recorded with jdk.internal.util.ByteArray
    // exported to an unnamed module).
    alias Aioobe = ArrayIndexOutOfBoundsException;
    alias Npe = NullPointerException;
    byte[] none = null;
    byte[2] two;
    byte[8] eight;
    byte[1] one;
    byte[4] four;
    throws!Npe(() { byteArraySetInt(none, 0, 1); }, `Cannot read the array length because "ba" is null`);
    throws!Npe(() { byteArrayGetChar(none, 0); }, `Cannot read the array length because "ba" is null`);
    throws!Npe(() { byteArraySetFloat(none, 0, 1); }, `Cannot read the array length because "ba" is null`);
    throws!Npe(() { byteArrayGetBoolean(none, 0); }, `Cannot load from byte/boolean array because "array" is null`);
    throws!Npe(() { byteArraySetBoolean(none, 0, true); }, `Cannot store to byte/boolean array because "array" is null`);
    throws!Aioobe(() { byteArraySetInt(two[], 0, 1); }, "Index 0 out of bounds for length -1");
    throws!Aioobe(() { byteArraySetInt(eight[], -1, 1); }, "Index -1 out of bounds for length 5");
    throws!Aioobe(() { byteArraySetInt(eight[], 5, 1); }, "Index 5 out of bounds for length 5");
    throws!Aioobe(() { byteArrayGetInt(eight[], 6); }, "Index 6 out of bounds for length 5");
    throws!Aioobe(() { byteArrayGetLong(eight[], 1); }, "Index 1 out of bounds for length 1");
    throws!Aioobe(() { byteArrayGetShort(one[], 0); }, "Index 0 out of bounds for length 0");
    throws!Aioobe(() { byteArraySetDouble(four[], 0, 1.0); }, "Index 0 out of bounds for length -3");
    throws!Aioobe(() { byteArrayGetFloat(four[], 1); }, "Index 1 out of bounds for length 1");
    throws!Aioobe(() { byteArrayGetBoolean(two[], 5); }, "Index 5 out of bounds for length 2");
    throws!Aioobe(() { byteArrayGetBoolean(two[], -1); }, "Index -1 out of bounds for length 2");
    throws!Aioobe(() { byteArraySetBoolean(two[], 2, true); }, "Index 2 out of bounds for length 2");
    // An offset near int.max doesn't wrap the bound check.
    throws!Aioobe(() { byteArrayGetLong(eight[], int.max); }, "Index 2147483647 out of bounds for length 1");
}
