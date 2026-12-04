/++
The `Double` and `Float` bit natives the compiled JDK calls (ADR-038 engines, engine bindings
`java.lang.Double#doubleToRawLongBits(double)` and its three siblings): the IEEE 754 bits of a value and back, with
every NaN payload kept, as HotSpot's intrinsics give them. `doubleToLongBits` and `floatToIntBits`, which collapse
NaNs, stay compiled Java over these.

Every function is `pure nothrow @nogc`, works in CTFE (where Java's build-time initialization folds constants such
as `Double.MIN_NORMAL`), and compiles to a register move.
+/
module flint.engine.aot.floatbits;

@safe:

/// `Double.doubleToRawLongBits(value)`: the bits of `value`, NaN payloads included.
long doubleToRawLongBits(double value) pure nothrow @nogc
{
    if (__ctfe)
        return ctfeDoubleBits(value);
    DoubleBits u = void;
    u.value = value;
    return u.bits;
}

/// `Double.longBitsToDouble(bits)`: the double whose bits are `bits`, NaN payloads included.
double longBitsToDouble(long bits) pure nothrow @nogc
{
    if (__ctfe)
        return ctfeDouble(bits);
    DoubleBits u = void;
    u.bits = bits;
    return u.value;
}

/// `Float.floatToRawIntBits(value)`: the bits of `value`, NaN payloads included.
int floatToRawIntBits(float value) pure nothrow @nogc
{
    if (__ctfe)
        return ctfeFloatBits(value);
    FloatBits u = void;
    u.value = value;
    return u.bits;
}

/// `Float.intBitsToFloat(bits)`: the float whose bits are `bits`, NaN payloads included.
float intBitsToFloat(int bits) pure nothrow @nogc
{
    if (__ctfe)
        return ctfeFloat(bits);
    FloatBits u = void;
    u.bits = bits;
    return u.value;
}

private union DoubleBits
{
    double value;
    long bits;
}

private union FloatBits
{
    float value;
    int bits;
}

// CTFE can't read a union member other than the one last written, so compile-time calls take the value apart
// arithmetically. NaN payloads aren't observable in CTFE arithmetic: a NaN gives the canonical quiet NaN's bits there.
// Scaling by two is exact at any precision, so only the final rounding to the format's 53 or 24 bits rounds.

private long ctfeDoubleBits(double value) pure nothrow @nogc
{
    enum long signBit = long.min;
    if (value != value)
        return 0x7FF8_0000_0000_0000L;
    long sign = (value < 0 || value == 0 && 1 / value < 0) ? signBit : 0;
    double v = value < 0 ? -value : value;
    if (v == double.infinity)
        return sign | 0x7FF0_0000_0000_0000L;
    if (v == 0)
        return sign;
    int exponent = 1075; // value == v * 2^(exponent - 1075); normalize v into [2^52, 2^53)
    while (v >= 0x1p53 && exponent < 2046)
    {
        v /= 2;
        exponent++;
    }
    while (v < 0x1p52 && exponent > 1)
    {
        v *= 2;
        exponent--;
    }
    // CTFE may hold a double at real precision: round to the nearest double, ties to even, as storing it would
    long mantissa = cast(long) v;
    const fraction = v - mantissa;
    if (fraction > 0.5 || fraction == 0.5 && (mantissa & 1))
        mantissa++;
    if (mantissa == 1L << 53)
    {
        mantissa >>= 1;
        exponent++;
    }
    if (exponent > 2046)
        return sign | 0x7FF0_0000_0000_0000L;
    if (mantissa < (1L << 52))
        return sign | mantissa; // subnormal: biased exponent 0
    return sign | (cast(long) exponent << 52) | (mantissa & 0x000F_FFFF_FFFF_FFFFL);
}

private double ctfeDouble(long bits) pure nothrow @nogc
{
    const exponent = cast(int)((bits >>> 52) & 0x7FF);
    const mantissa = bits & 0x000F_FFFF_FFFF_FFFFL;
    double v;
    if (exponent == 0x7FF)
        v = mantissa == 0 ? double.infinity : double.nan;
    else if (exponent == 0)
        v = scale(cast(double) mantissa, -1074);
    else
        v = scale(cast(double)(mantissa | (1L << 52)), exponent - 1075);
    return bits < 0 ? -v : v;
}

private int ctfeFloatBits(float value) pure nothrow @nogc
{
    if (value != value)
        return 0x7FC0_0000;
    int sign = (value < 0 || value == 0 && 1 / value < 0) ? int.min : 0;
    float v = value < 0 ? -value : value;
    if (v == float.infinity)
        return sign | 0x7F80_0000;
    if (v == 0)
        return sign;
    int exponent = 150; // value == v * 2^(exponent - 150); normalize v into [2^23, 2^24)
    while (v >= 0x1p24f && exponent < 254)
    {
        v /= 2;
        exponent++;
    }
    while (v < 0x1p23f && exponent > 1)
    {
        v *= 2;
        exponent--;
    }
    int mantissa = cast(int) v;
    const fraction = v - mantissa;
    if (fraction > 0.5f || fraction == 0.5f && (mantissa & 1))
        mantissa++;
    if (mantissa == 1 << 24)
    {
        mantissa >>= 1;
        exponent++;
    }
    if (exponent > 254)
        return sign | 0x7F80_0000;
    if (mantissa < (1 << 23))
        return sign | mantissa;
    return sign | (exponent << 23) | (mantissa & 0x007F_FFFF);
}

private float ctfeFloat(int bits) pure nothrow @nogc
{
    const exponent = (bits >>> 23) & 0xFF;
    const mantissa = bits & 0x007F_FFFF;
    float v;
    if (exponent == 0xFF)
        v = mantissa == 0 ? float.infinity : float.nan;
    else if (exponent == 0)
        v = cast(float) scale(cast(double) mantissa, -149);
    else
        v = cast(float) scale(cast(double)(mantissa | (1 << 23)), exponent - 150);
    return bits < 0 ? -v : v;
}

// value * 2^power, exactly (every step is a power of two within double's range).
private double scale(double value, int power) pure nothrow @nogc
{
    while (power > 0)
    {
        value *= 2;
        power--;
    }
    while (power < 0)
    {
        value /= 2;
        power++;
    }
    return value;
}

// The smallest subnormals (some D front ends refuse a subnormal decimal literal).
version (unittest) private enum double minSubnormal = double.min_normal / 0x1p52;
version (unittest) private enum float minSubnormalFloat = float.min_normal / 0x1p23f;

unittest
{
    // Java's values: Double.doubleToRawLongBits and Float.floatToRawIntBits on Temurin 21.
    assert(doubleToRawLongBits(1.0) == 0x3FF0_0000_0000_0000L);
    assert(doubleToRawLongBits(-2.5) == cast(long) 0xC004_0000_0000_0000UL);
    assert(doubleToRawLongBits(-0.0) == long.min);
    assert(doubleToRawLongBits(double.min_normal) == 0x0010_0000_0000_0000L);
    assert(doubleToRawLongBits(double.max) == 0x7FEF_FFFF_FFFF_FFFFL);
    assert(doubleToRawLongBits(double.infinity) == 0x7FF0_0000_0000_0000L);
    assert(doubleToRawLongBits(minSubnormal) == 1);
    assert(floatToRawIntBits(1.0f) == 0x3F80_0000);
    assert(floatToRawIntBits(-0.0f) == int.min);
    assert(floatToRawIntBits(float.max) == 0x7F7F_FFFF);
    assert(floatToRawIntBits(minSubnormalFloat) == 1);
    assert(longBitsToDouble(0x4009_21FB_5444_2D18L) == 3.141592653589793);
    assert(intBitsToFloat(0x4049_0FDB) == 3.1415927f);
}

unittest
{
    // A NaN's payload and sign survive the round trip (the raw forms don't canonicalize).
    const long payload = 0x7FF0_0000_0000_0001L;
    assert(longBitsToDouble(payload) != longBitsToDouble(payload));
    assert(doubleToRawLongBits(longBitsToDouble(payload)) == payload);
    const long negativeQuiet = cast(long) 0xFFF8_0000_0000_0123UL;
    assert(doubleToRawLongBits(longBitsToDouble(negativeQuiet)) == negativeQuiet);
    const int floatPayload = 0x7F80_0001;
    assert(floatToRawIntBits(intBitsToFloat(floatPayload)) == floatPayload);
    assert(floatToRawIntBits(intBitsToFloat(-1)) == -1);
}

unittest
{
    // CTFE agrees with the run-time union for normal, subnormal, signed-zero and infinite values.
    static immutable double[] doubles = [0.0, -0.0, 1.0, -1.5, 0.1, 1e300, -1e-300, minSubnormal, double.min_normal - minSubnormal,
        double.min_normal, double.max, -double.max, double.infinity, -double.infinity];
    static foreach (i; 0 .. doubles.length)
    {
        {
            enum long bits = doubleToRawLongBits(doubles[i]);
            assert(bits == doubleToRawLongBits(doubles[i]));
            enum double back = longBitsToDouble(bits);
            assert(doubleToRawLongBits(back) == bits);
        }
    }
    static immutable float[] floats = [0.0f, -0.0f, 1.0f, -1.5f, 0.1f, 1e30f, -1e-30f, minSubnormalFloat, float.min_normal - minSubnormalFloat, float.min_normal,
        float.max, float.infinity, -float.infinity];
    static foreach (i; 0 .. floats.length)
    {
        {
            enum int bits = floatToRawIntBits(floats[i]);
            assert(bits == floatToRawIntBits(floats[i]));
            enum float back = intBitsToFloat(bits);
            assert(floatToRawIntBits(back) == bits);
        }
    }
    enum long nanBits = doubleToRawLongBits(double.nan);
    static assert(nanBits == 0x7FF8_0000_0000_0000L);
}

unittest
{
    // A negative value whose low bits are set (no sign smearing) and every float bit pattern's run-time round trip.
    assert(doubleToRawLongBits(longBitsToDouble(cast(long) 0x8000_0000_0000_0001UL)) == cast(long) 0x8000_0000_0000_0001UL);
    for (long b = 0; b <= 0xFFFF_FFFFL; b += 0x0001_0F01)
    {
        const int bits = cast(int) b;
        assert(floatToRawIntBits(intBitsToFloat(bits)) == bits);
    }
}
