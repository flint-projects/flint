// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import "strings"

// stringMembersModule is the runtime module of String's members (CL85): library.json's String intrinsics name it.
const stringMembersModule = "stringmembers"

// stringMembersText is the runtime stringmembers module (CL85): java.lang.String's members over Java's view of a D
// string, its UTF-16 code units (R14: the D string holds no lone surrogate; one a result would hold is U+FFFD), with
// OpenJDK 21's results and its StringIndexOutOfBoundsException messages (Preconditions' SIOOBE_FORMATTER). An ASCII
// string's UTF-16 index is its byte index, so those take no conversion. A null String is empty (R26). The module is
// apart from `strings` (which flint:java-throwables holds) so only a caller of one of them reads it. sm and sn are the
// compiled StringIndexOutOfBoundsException's module and D name.
func stringMembersText(p, sm, sn string) string {
	return strings.NewReplacer("PREFIX.", p, "SIOOBE_MODULE", sm, "SIOOBE", sn).Replace(stringMembersD)
}

const stringMembersD = `/// Java's String members over Java's view of a D string, its UTF-16 code units (R14, CL85).
module PREFIX.stringmembers;

import PREFIX.strings : javaString;
import SIOOBE_MODULE : SIOOBE;

@safe:

/// Java's ` + "`s.indexOf(ch)`" + `: the first index of a UTF-16 unit, or of a supplementary code point's surrogates.
int javaIndexOf(string s, int ch) pure nothrow
{
    return javaIndexOf(s, ch, 0);
}

/// Java's ` + "`s.indexOf(ch, fromIndex)`" + `: a negative fromIndex is 0.
int javaIndexOf(string s, int ch, int fromIndex) pure nothrow
{
    if (ascii(s))
        return indexOfChar(s, ch, fromIndex);
    return indexOfChar(units(s), ch, fromIndex);
}

/// Java's ` + "`s.indexOf(str)`" + `.
int javaIndexOf(string s, string str) pure nothrow
{
    return javaIndexOf(s, str, 0);
}

/// Java's ` + "`s.indexOf(str, fromIndex)`" + `: fromIndex clamped to the string; an empty str is found there.
int javaIndexOf(string s, string str, int fromIndex) pure nothrow
{
    if (ascii(s) && ascii(str))
        return indexOfString(s, str, fromIndex);
    return indexOfString(units(s), units(str), fromIndex);
}

/// Java's ` + "`s.lastIndexOf(ch)`" + `.
int javaLastIndexOf(string s, int ch) pure nothrow
{
    return javaLastIndexOf(s, ch, int.max);
}

/// Java's ` + "`s.lastIndexOf(ch, fromIndex)`" + `: the search starts at fromIndex, or at the end.
int javaLastIndexOf(string s, int ch, int fromIndex) pure nothrow
{
    if (ascii(s))
        return lastIndexOfChar(s, ch, fromIndex);
    return lastIndexOfChar(units(s), ch, fromIndex);
}

/// Java's ` + "`s.lastIndexOf(str)`" + `.
int javaLastIndexOf(string s, string str) pure nothrow
{
    return javaLastIndexOf(s, str, int.max);
}

/// Java's ` + "`s.lastIndexOf(str, fromIndex)`" + `: the rightmost match at or before fromIndex.
int javaLastIndexOf(string s, string str, int fromIndex) pure nothrow
{
    if (ascii(s) && ascii(str))
        return lastIndexOfString(s, str, fromIndex);
    return lastIndexOfString(units(s), units(str), fromIndex);
}

/// Java's ` + "`s.substring(beginIndex)`" + `.
string javaSubstring(string s, int beginIndex) pure
{
    if (ascii(s))
        return javaSubstring(s, beginIndex, cast(int) s.length);
    return javaSubstring(s, beginIndex, cast(int) units(s).length);
}

/// Java's ` + "`s.substring(beginIndex, endIndex)`" + `: StringIndexOutOfBoundsException for a range outside the string.
string javaSubstring(string s, int beginIndex, int endIndex) pure
{
    if (ascii(s))
    {
        checkBeginEnd(beginIndex, endIndex, cast(int) s.length);
        return s[beginIndex .. endIndex];
    }
    auto u = units(s);
    checkBeginEnd(beginIndex, endIndex, cast(int) u.length);
    if (beginIndex == 0 && endIndex == u.length)
        return s;
    return fromUnits(u[beginIndex .. endIndex]);
}

/// Java's ` + "`s.startsWith(prefix)`" + `.
bool javaStartsWith(string s, string prefix) pure nothrow
{
    return javaStartsWith(s, prefix, 0);
}

/// Java's ` + "`s.startsWith(prefix, toffset)`" + `: false for an offset outside the string.
bool javaStartsWith(string s, string prefix, int toffset) pure nothrow
{
    if (ascii(s) && ascii(prefix))
        return startsAt(s, prefix, toffset);
    return startsAt(units(s), units(prefix), toffset);
}

/// Java's ` + "`s.endsWith(suffix)`" + `.
bool javaEndsWith(string s, string suffix) pure nothrow
{
    if (ascii(s) && ascii(suffix))
        return startsAt(s, suffix, cast(int) s.length - cast(int) suffix.length);
    auto u = units(s);
    auto v = units(suffix);
    return startsAt(u, v, cast(int) u.length - cast(int) v.length);
}

/// Java's ` + "`s.contains(str)`" + ` for a String argument.
bool javaContains(string s, string str) pure nothrow
{
    return javaIndexOf(s, str, 0) >= 0;
}

/// Java's ` + "`s.trim()`" + `: the string without its leading and trailing units at or below U+0020.
string javaTrim(string s) pure nothrow
{
    // a unit at or below U+0020 is one byte in UTF-8, and no byte of a multi-byte sequence is
    size_t begin = 0, end = s.length;
    while (begin < end && s[begin] <= ' ')
        begin++;
    while (begin < end && s[end - 1] <= ' ')
        end--;
    return s[begin .. end];
}

/// Java's ` + "`s.toCharArray()`" + `: a new array of the UTF-16 units.
wchar[] javaToCharArray(string s) pure nothrow
{
    return units(s);
}

/// Java's ` + "`s.getChars(srcBegin, srcEnd, dst, dstBegin)`" + `: the units in [srcBegin, srcEnd) copied into dst at
/// dstBegin, StringIndexOutOfBoundsException for either range outside its array.
void javaGetChars(string s, int srcBegin, int srcEnd, wchar[] dst, int dstBegin) pure
{
    auto u = units(s);
    checkBeginEnd(srcBegin, srcEnd, cast(int) u.length);
    const count = srcEnd - srcBegin;
    if ((dstBegin | count) < 0 || count > cast(long) dst.length - dstBegin)
        throw new SIOOBE("Range [" ~ javaString(dstBegin) ~ ", " ~ javaString(dstBegin) ~ " + " ~ javaString(count) ~
                ") out of bounds for length " ~ javaString(cast(int) dst.length));
    dst[dstBegin .. dstBegin + count] = u[srcBegin .. srcEnd];
}

/// Java's ` + "`s.codePointAt(index)`" + `: the code point a surrogate pair at index makes, else the unit.
int javaCodePointAt(string s, int index) pure
{
    auto u = units(s);
    checkIndex(index, cast(int) u.length);
    const c1 = u[index];
    if (c1 >= 0xD800 && c1 <= 0xDBFF && index + 1 < u.length)
    {
        const c2 = u[index + 1];
        if (c2 >= 0xDC00 && c2 <= 0xDFFF)
            return 0x10000 + ((c1 - 0xD800) << 10) + (c2 - 0xDC00);
    }
    return c1;
}

/// Java's ` + "`s.codePointBefore(index)`" + `: the code point a surrogate pair before index makes, else the unit.
int javaCodePointBefore(string s, int index) pure
{
    auto u = units(s);
    checkIndex(index - 1, cast(int) u.length);
    const c2 = u[index - 1];
    if (c2 >= 0xDC00 && c2 <= 0xDFFF && index - 2 >= 0)
    {
        const c1 = u[index - 2];
        if (c1 >= 0xD800 && c1 <= 0xDBFF)
            return 0x10000 + ((c1 - 0xD800) << 10) + (c2 - 0xDC00);
    }
    return c2;
}

/// Java's ` + "`s.compareTo(other)`" + `: the difference of the first differing UTF-16 units, else of the lengths.
int javaCompareTo(string s, string other) pure nothrow
{
    if (ascii(s) && ascii(other))
        return compareUnits(s, other);
    return compareUnits(units(s), units(other));
}

/// Java's ` + "`s.hashCode()`" + `: the polynomial in 31 over the UTF-16 units, in int arithmetic.
int javaHashCode(string s) pure nothrow
{
    int h = 0;
    if (ascii(s))
    {
        foreach (c; s)
            h = 31 * h + c;
        return h;
    }
    foreach (c; units(s))
        h = 31 * h + c;
    return h;
}

/// Java's ` + "`s.concat(str)`" + `.
string javaConcat(string s, string str) pure nothrow
{
    return str.length == 0 ? s : s ~ str;
}

/// Java's ` + "`s.replace(oldChar, newChar)`" + `: every unit oldChar replaced; the string itself when none is.
string javaReplace(string s, wchar oldChar, wchar newChar) pure nothrow
{
    if (oldChar == newChar)
        return s;
    auto u = units(s);
    bool found;
    foreach (ref c; u)
    {
        if (c == oldChar)
        {
            c = newChar;
            found = true;
        }
    }
    return found ? fromUnits(u) : s;
}

/// Java's ` + "`s.regionMatches(toffset, other, ooffset, len)`" + `: the regions' units are equal (false for a region
/// outside its string; true for len <= 0 otherwise).
bool javaRegionMatches(string s, int toffset, string other, int ooffset, int len) pure nothrow
{
    auto u = units(s);
    auto v = units(other);
    if (ooffset < 0 || toffset < 0 || toffset > cast(long) u.length - len || ooffset > cast(long) v.length - len)
        return false;
    if (len <= 0)
        return true;
    return u[toffset .. toffset + len] == v[ooffset .. ooffset + len];
}

// Whether every byte is ASCII: a UTF-16 index is then the byte index.
private bool ascii(scope const(char)[] s) pure nothrow @nogc
{
    foreach (c; s)
        if (c >= 0x80)
            return false;
    return true;
}

// The UTF-16 code units of a UTF-8 string, in a new array.
private wchar[] units(scope const(char)[] s) pure nothrow
{
    auto u = new wchar[](s.length);
    size_t k, i;
    while (i < s.length)
    {
        uint c = s[i];
        size_t n = 1;
        if (c >= 0xF0)
            n = 4;
        else if (c >= 0xE0)
            n = 3;
        else if (c >= 0xC0)
            n = 2;
        if (n > 1)
        {
            c &= 0x7F >> n;
            foreach (j; 1 .. n)
                c = c << 6 | (i + j < s.length ? s[i + j] & 0x3F : 0);
        }
        if (c >= 0x10000)
        {
            u[k++] = cast(wchar)(0xD800 + ((c - 0x10000) >> 10));
            u[k++] = cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF));
        }
        else
            u[k++] = cast(wchar) c;
        i += n;
    }
    return u[0 .. k];
}

// A UTF-8 string of UTF-16 code units; a lone surrogate is U+FFFD (R14).
private string fromUnits(scope const(wchar)[] u) pure nothrow
{
    auto b = new char[](u.length * 3);
    size_t k;
    for (size_t i = 0; i < u.length; i++)
    {
        uint c = u[i];
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < u.length && u[i + 1] >= 0xDC00 && u[i + 1] <= 0xDFFF)
        {
            c = 0x10000 + ((c - 0xD800) << 10) + (u[i + 1] - 0xDC00);
            i++;
        }
        else if (c >= 0xD800 && c <= 0xDFFF)
            c = 0xFFFD;
        if (c < 0x80)
            b[k++] = cast(char) c;
        else if (c < 0x800)
        {
            b[k++] = cast(char)(0xC0 | c >> 6);
            b[k++] = cast(char)(0x80 | c & 0x3F);
        }
        else if (c < 0x10000)
        {
            b[k++] = cast(char)(0xE0 | c >> 12);
            b[k++] = cast(char)(0x80 | c >> 6 & 0x3F);
            b[k++] = cast(char)(0x80 | c & 0x3F);
        }
        else
        {
            b[k++] = cast(char)(0xF0 | c >> 18);
            b[k++] = cast(char)(0x80 | c >> 12 & 0x3F);
            b[k++] = cast(char)(0x80 | c >> 6 & 0x3F);
            b[k++] = cast(char)(0x80 | c & 0x3F);
        }
    }
    return b[0 .. k].idup;
}

// StringLatin1/StringUTF16.indexOf(value, ch, fromIndex, length): a BMP unit, or a valid supplementary code point's
// surrogate pair.
private int indexOfChar(C)(scope const(C)[] u, int ch, int fromIndex) pure nothrow @nogc
{
    const n = cast(int) u.length;
    if (fromIndex < 0)
        fromIndex = 0;
    if (ch < 0x10000)
    {
        for (int i = fromIndex; i < n; i++)
            if (u[i] == ch)
                return i;
        return -1;
    }
    if (ch > 0x10FFFF)
        return -1;
    const hi = 0xD800 + ((ch - 0x10000) >> 10), lo = 0xDC00 + ((ch - 0x10000) & 0x3FF);
    for (int i = fromIndex; i < n - 1; i++)
        if (u[i] == hi && u[i + 1] == lo)
            return i;
    return -1;
}

// StringLatin1/StringUTF16.lastIndexOf(value, ch, fromIndex).
private int lastIndexOfChar(C)(scope const(C)[] u, int ch, int fromIndex) pure nothrow @nogc
{
    const n = cast(int) u.length;
    if (ch < 0x10000)
    {
        for (int i = fromIndex < n - 1 ? fromIndex : n - 1; i >= 0; i--)
            if (u[i] == ch)
                return i;
        return -1;
    }
    if (ch > 0x10FFFF)
        return -1;
    const hi = 0xD800 + ((ch - 0x10000) >> 10), lo = 0xDC00 + ((ch - 0x10000) & 0x3FF);
    for (int i = fromIndex < n - 2 ? fromIndex : n - 2; i >= 0; i--)
        if (u[i] == hi && u[i + 1] == lo)
            return i;
    return -1;
}

// String.indexOf(src, coder, count, tgt, fromIndex).
private int indexOfString(C)(scope const(C)[] u, scope const(C)[] t, int fromIndex) pure nothrow @nogc
{
    const n = cast(int) u.length, m = cast(int) t.length;
    fromIndex = fromIndex < 0 ? 0 : fromIndex > n ? n : fromIndex;
    if (m > n - fromIndex)
        return -1;
    if (m == 0)
        return fromIndex;
    for (int i = fromIndex; i <= n - m; i++)
        if (u[i .. i + m] == t)
            return i;
    return -1;
}

// String.lastIndexOf(src, coder, count, tgt, fromIndex).
private int lastIndexOfString(C)(scope const(C)[] u, scope const(C)[] t, int fromIndex) pure nothrow @nogc
{
    const n = cast(int) u.length, m = cast(int) t.length;
    if (fromIndex > n - m)
        fromIndex = n - m;
    if (fromIndex < 0)
        return -1;
    if (m == 0)
        return fromIndex;
    for (int i = fromIndex; i >= 0; i--)
        if (u[i .. i + m] == t)
            return i;
    return -1;
}

// String.startsWith(prefix, toffset).
private bool startsAt(C)(scope const(C)[] u, scope const(C)[] p, int toffset) pure nothrow @nogc
{
    if (toffset < 0 || toffset > cast(int) u.length - cast(int) p.length)
        return false;
    return u[toffset .. toffset + p.length] == p;
}

// StringLatin1/StringUTF16.compareTo.
private int compareUnits(C)(scope const(C)[] u, scope const(C)[] v) pure nothrow @nogc
{
    const k = u.length < v.length ? u.length : v.length;
    foreach (i; 0 .. k)
        if (u[i] != v[i])
            return u[i] - v[i];
    return cast(int) u.length - cast(int) v.length;
}

// String.checkIndex: Preconditions.checkIndex with SIOOBE_FORMATTER.
private void checkIndex(int index, int length) pure
{
    if (index < 0 || index >= length)
        throw new SIOOBE("Index " ~ javaString(index) ~ " out of bounds for length " ~ javaString(length));
}

// String.checkBoundsBeginEnd: Preconditions.checkFromToIndex with SIOOBE_FORMATTER.
private void checkBeginEnd(int begin, int end, int length) pure
{
    if (begin < 0 || begin > end || end > length)
        throw new SIOOBE("Range [" ~ javaString(begin) ~ ", " ~ javaString(end) ~ ") out of bounds for length " ~
                javaString(length));
}
`
