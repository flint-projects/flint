/++
`jdk.internal.util.ArraysSupport.mismatch` (`arraysSupportMismatch`), the primitive-array comparison under the compiled `Arrays.equals`,
`Arrays.mismatch`, `Arrays.compare`, `String` and the buffers (ADR-038 engines; engine bindings
`jdk.internal.util.ArraysSupport#mismatch(byte[],int,byte[],int,int)` and its siblings). HotSpot implements it with
`Unsafe` word loads (`vectorizedMismatch`); here equal 32-element blocks are skipped with the compiler's block
compare (`memcmp` for the integral types) and only the block that differs is scanned.

The result is Java's: the index of the first differing element relative to the ranges' starts, or -1 when the
ranges are equal; a length of 0 or less compares nothing and gives -1, as the JDK's loops do (`StringLatin1.compareTo`
passes `Math.min` of two lengths unchecked). `float` and `double` elements compare by `floatToIntBits`/`doubleToLongBits`: every NaN equals
every NaN, and 0.0 differs from -0.0. As in the JDK, the caller has checked the ranges (`Arrays.rangeCheck`); a
range outside an array is a contract violation, which D's bounds check reports as a `RangeError`.

Each function is a template over the element type, `pure nothrow @nogc`, and allocates nothing. The D names carry
the engine's prefix: a compiled class's own member of the Java name (`Arrays.mismatch`) would hide an imported
`mismatch` inside that class.
+/
module flint.engine.aot.arraysupport;

import flint.engine.aot.floatbits : doubleToRawLongBits, floatToRawIntBits;

@safe:

/// `ArraysSupport.mismatch(a, aFromIndex, b, bFromIndex, length)` for any primitive element type.
int arraysSupportMismatch(T)(scope const(T)[] a, int aFromIndex, scope const(T)[] b, int bFromIndex, int length) pure nothrow @nogc
    if (__traits(isArithmetic, T))
in (aFromIndex >= 0 && bFromIndex >= 0, "ArraysSupport's caller checked the ranges")
{
    if (length <= 0)
        return -1;
    return firstDifference(a[aFromIndex .. aFromIndex + length], b[bFromIndex .. bFromIndex + length]);
}

/// `ArraysSupport.mismatch(a, b, length)`: the ranges `[0, length)` of both arrays.
int arraysSupportMismatch(T)(scope const(T)[] a, scope const(T)[] b, int length) pure nothrow @nogc
    if (__traits(isArithmetic, T))
{
    if (length <= 0)
        return -1;
    return firstDifference(a[0 .. length], b[0 .. length]);
}

private enum blockLength = 32;

private int firstDifference(T)(scope const(T)[] a, scope const(T)[] b) pure nothrow @nogc
{
    size_t at = 0;
    static if (is(T == float) || is(T == double))
    {
        // Java's NaN rule makes bit-unequal elements equal, so no block compare: element by element
        for (; at < a.length; at++)
            if (!javaEquals(a[at], b[at]))
                return cast(int) at;
    }
    else
    {
        while (a.length - at >= blockLength && a[at .. at + blockLength] == b[at .. at + blockLength])
            at += blockLength;
        for (; at < a.length; at++)
            if (a[at] != b[at])
                return cast(int) at;
    }
    return -1;
}

// Float.floatToIntBits(x) == Float.floatToIntBits(y): raw bits, with every NaN collapsed to one.
private bool javaEquals(float x, float y) pure nothrow @nogc
{
    return floatToRawIntBits(x) == floatToRawIntBits(y) || x != x && y != y;
}

private bool javaEquals(double x, double y) pure nothrow @nogc
{
    return doubleToRawLongBits(x) == doubleToRawLongBits(y) || x != x && y != y;
}

unittest
{
    // Temurin 21's ArraysSupport.mismatch on the forms the JDK calls.
    byte[] a = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    byte[] b = [1, 2, 3, 4, 5, 6, 7, 8, 0, 10];
    assert(arraysSupportMismatch(a, b, 10) == 8);
    assert(arraysSupportMismatch(a, b, 8) == -1);
    assert(arraysSupportMismatch(a, 2, b, 2, 6) == -1);
    assert(arraysSupportMismatch(a, 2, b, 2, 7) == 6);
    assert(arraysSupportMismatch(a, 9, b, 9, 1) == -1);
    assert(arraysSupportMismatch(a, 10, b, 10, 0) == -1);
    assert(arraysSupportMismatch(a, b, -3) == -1 && arraysSupportMismatch(a, 0, b, 0, -1) == -1);
    assert(arraysSupportMismatch(a, 0, b, 1, 3) == 0);
    bool[] t = [true, false, true];
    bool[] u = [true, false, false];
    assert(arraysSupportMismatch(t, u, 3) == 2 && arraysSupportMismatch(t, u, 2) == -1);
    wchar[] c = "flint"w.dup;
    wchar[] d = "flirt"w.dup;
    assert(arraysSupportMismatch(c, d, 5) == 3);
}

unittest
{
    // Blocks: a difference in the last element of a long range, at a block's first element, and none at all.
    int[] a = new int[100];
    int[] b = new int[100];
    foreach (i; 0 .. 100)
        a[i] = b[i] = i * 7;
    assert(arraysSupportMismatch(a, b, 100) == -1);
    b[99] = -1;
    assert(arraysSupportMismatch(a, b, 100) == 99);
    assert(arraysSupportMismatch(a, 1, b, 1, 98) == -1);
    b[64] = -1;
    assert(arraysSupportMismatch(a, b, 100) == 64);
    assert(arraysSupportMismatch(a, 33, b, 33, 67) == 31);
    long[] l = [long.min, 0, long.max];
    long[] m = [long.min, 0, long.max - 1];
    assert(arraysSupportMismatch(l, m, 3) == 2);
    short[] s = [short.min];
    assert(arraysSupportMismatch(s, s, 1) == -1);
}

unittest
{
    // Java's floating rule: NaNs match whatever their payload, 0.0 and -0.0 don't.
    import flint.engine.aot.floatbits : longBitsToDouble, intBitsToFloat;

    double[] x = [1.0, double.nan, 0.0, 3.0];
    double[] y = [1.0, longBitsToDouble(0x7FF0_0000_0000_0001L), -0.0, 3.0];
    assert(arraysSupportMismatch(x, y, 4) == 2);
    assert(arraysSupportMismatch(x, y, 2) == -1);
    assert(arraysSupportMismatch(x, 3, y, 3, 1) == -1);
    float[] f = [float.nan, 2.0f];
    float[] g = [intBitsToFloat(0x7FC0_0001), 2.5f];
    assert(arraysSupportMismatch(f, g, 2) == 1 && arraysSupportMismatch(f, g, 1) == -1);
    assert(arraysSupportMismatch(f, 0, g, 0, 0) == -1);
}
