// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java's floating-to-integral conversions (JLS 5.1.3) for porter-translated bodies (rulebook B14): NaN becomes 0,
/// and a value beyond the target's range becomes its nearest bound, where D's cast is undefined.
module flint.java.internal.primitives;

@safe:

/// `(int) value`.
int d2i(double value) pure nothrow @nogc
{
    if (value != value)
        return 0;
    if (value >= 2_147_483_647.0)
        return int.max;
    if (value <= -2_147_483_648.0)
        return int.min;
    return cast(int) value;
}

/// `(long) value`.
long d2l(double value) pure nothrow @nogc
{
    if (value != value)
        return 0;
    if (value >= 9.223_372_036_854_775_807e18)
        return long.max;
    if (value <= -9.223_372_036_854_775_808e18)
        return long.min;
    return cast(long) value;
}

///
unittest
{
    assert(d2i(double.nan) == 0);
    assert(d2i(1e10) == int.max && d2i(-1e10) == int.min);
    assert(d2i(-2.9) == -2 && d2i(2.9) == 2);
    assert(d2i(float.infinity) == int.max);
    assert(d2l(double.nan) == 0 && d2l(1e19) == long.max && d2l(-1e19) == long.min);
    assert(d2l(-0.5) == 0 && d2l(123_456_789_012.75) == 123_456_789_012);
    assert(cast(byte) d2i(300.7) == 44); // Java's (byte) 300.7: d2i, then narrowing
}
