// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine binding of `jdk.internal.icu.text.NormalizerBase`'s `normalize(String, Form)` and
`isNormalized(String, Form)`: Unicode normalization (NFD, NFC, NFKD, NFKC) over the pinned utf8proc, answering as
Java 21's Unicode 15.0 data does.

utf8proc implements a later Unicode version. The Unicode normalization stability policy never changes the
decomposition, combining class or composition of an assigned character, so the two agree on every character Java 21
defines. A character Java 21 leaves undefined has no decomposition and combining class 0 there and never composes,
so it is a boundary no normalization crosses: the engine passes the characters utf8proc assigns and Java 21 doesn't
(`normalization.data`) through unchanged and normalizes the text between them. Flint strings are UTF-8 with Java's
lone surrogates already U+FFFD (R14), which every form keeps.
+/
module flint.java.text.internal.normalization;

import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.internal.normalization.ffi.utf8proc : compat, compose, decompose, stable, utf8procMap;
import flint.java.text.internal.normalization.data : laterCodePoints;
import flint.java.text.normalizer : Normalizer;

@safe:

/// `NormalizerBase.normalize(text, form)`.
string normalizeText(string text, Normalizer.Form form)
{
    if (isAscii(text))
        return text; // every form leaves ASCII as it is
    static immutable int[4] options = [
        stable | decompose, stable | compose, stable | decompose | compat, stable | compose | compat
    ];
    const option = options[form];
    char[] result;
    size_t start, at;
    while (at < text.length)
    {
        size_t next = at;
        const c = decode(text, next);
        if (isLater(c))
        {
            result ~= map(text[start .. at], option);
            result ~= text[at .. next];
            start = next;
        }
        at = next;
    }
    if (start == 0)
        return map(text, option);
    result ~= map(text[start .. $], option);
    return result.idup;
}

/// `NormalizerBase.isNormalized(text, form)`: whether normalizing changes nothing.
bool isNormalizedText(string text, Normalizer.Form form)
{
    return isAscii(text) || normalizeText(text, form) == text;
}

private string map(scope const(char)[] text, int option)
{
    if (text.length == 0)
        return "";
    string mapped;
    if (!utf8procMap(text, option, mapped))
        throw new UnsupportedOperationException("Normalizer needs the pinned utf8proc (FlintNativeUtf8proc)");
    return mapped;
}

private bool isAscii(scope const(char)[] text) pure nothrow @nogc
{
    foreach (c; text)
        if (c >= 0x80)
            return false;
    return true;
}

// The code point at `index` (valid UTF-8), and `index` moved past it.
private dchar decode(scope const(char)[] text, ref size_t index) pure nothrow @nogc
{
    const lead = cast(ubyte) text[index];
    if (lead < 0x80)
    {
        index++;
        return lead;
    }
    const length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : 2;
    uint c = lead & (0xFF >> (length + 1));
    foreach (i; 1 .. length)
        c = (c << 6) | (index + i < text.length ? text[index + i] & 0x3F : 0);
    index += length;
    return c;
}

// Whether utf8proc assigns `c` and Java 21 doesn't.
private bool isLater(dchar c) pure nothrow @nogc
{
    size_t low, high = laterCodePoints.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        if (c < laterCodePoints[middle][0])
            high = middle;
        else if (c > laterCodePoints[middle][1])
            low = middle + 1;
        else
            return true;
    }
    return false;
}

@("normalization: the four forms, and characters Java 21 doesn't define pass through")
unittest
{
    version (FlintNativeUtf8proc)
    {
        assert(normalizeText("é", Normalizer.Form.NFC) == "é");
        assert(normalizeText("é", Normalizer.Form.NFD) == "é");
        assert(normalizeText("ﬁ", Normalizer.Form.NFKC) == "fi" && normalizeText("ﬁ", Normalizer.Form.NFC) == "ﬁ");
        assert(normalizeText("ẛ̣", Normalizer.Form.NFKD) == "ṩ");
        assert(normalizeText("가", Normalizer.Form.NFD) == "가");
        // U+0897 (ARABIC PEPET, Unicode 16) is a nonspacing mark utf8proc would reorder; Java 21 leaves it as is.
        assert(normalizeText("aࢗ́", Normalizer.Form.NFC) == "aࢗ́");
        assert(isNormalizedText("abc", Normalizer.Form.NFD) && !isNormalizedText("é", Normalizer.Form.NFD));
    }
    assert(isLater(0x897) && !isLater(0x301) && !isLater('a'));
    assert(normalizeText("plain", Normalizer.Form.NFKC) == "plain");
}
