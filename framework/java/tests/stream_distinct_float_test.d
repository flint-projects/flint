module stream_distinct_float_test;

import flint.java.util.stream : Stream;

@safe:

// Temurin 21.0.13+9: a Stream.distinct() over boxed Double or Float uses Double.equals/Float.equals. Every NaN is
// equal to every other NaN (doubleToLongBits/floatToIntBits canonicalizes them), while +0.0 and -0.0 are unequal.
// D's associative-array equality is the opposite on both counts: it keeps each NaN and merges the signed zeros, so
// the floating branches need Java's bit semantics.

unittest
{
    auto kept = Stream!double.of(double.nan, double.nan, 0.0, -0.0, 1.0).distinct().toArray();
    assert(kept.length == 4, "double distinct did not follow Double.equals");
    assert(kept[0] != kept[0], "double distinct did not keep a (single) NaN first");
    assert(kept[1] == 0.0 && 1.0 / kept[1] > 0, "double distinct dropped or reordered +0.0");
    assert(kept[2] == 0.0 && 1.0 / kept[2] < 0, "double distinct merged -0.0 with +0.0");
    assert(kept[3] == 1.0);
}

unittest
{
    auto kept = Stream!float.of(float.nan, float.nan, 0.0f, -0.0f, 1.0f).distinct().toArray();
    assert(kept.length == 4, "float distinct did not follow Float.equals");
    assert(kept[0] != kept[0], "float distinct did not keep a (single) NaN first");
    assert(kept[1] == 0.0f && 1.0f / kept[1] > 0, "float distinct dropped or reordered +0.0");
    assert(kept[2] == 0.0f && 1.0f / kept[2] < 0, "float distinct merged -0.0 with +0.0");
    assert(kept[3] == 1.0f);
}
