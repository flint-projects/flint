// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java's UTF-16 view of D strings, for the java.text types whose indexes count UTF-16 code units.
module flint.java.text.internal.utf16units;

@safe:

/// The UTF-16 code units of `text` (malformed UTF-8 becomes U+FFFD).
wchar[] toUtf16(scope const(char)[] text) pure nothrow
{
    auto result = new wchar[text.length];
    size_t length;
    size_t i;
    while (i < text.length)
    {
        dchar c = text[i];
        size_t width = 1;
        if (c >= 0x80)
        {
            width = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 0;
            if (width == 0 || i + width > text.length)
            {
                c = 0xFFFD;
                width = 1;
            }
            else
            {
                c &= width == 2 ? 0x1F : width == 3 ? 0x0F : 0x07;
                foreach (k; 1 .. width)
                    c = (c << 6) | (text[i + k] & 0x3F);
            }
        }
        i += width;
        if (c >= 0x10000)
        {
            result[length++] = cast(wchar)(0xD800 + ((c - 0x10000) >> 10));
            result[length++] = cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF));
        }
        else
            result[length++] = cast(wchar) c;
    }
    return result[0 .. length];
}

/// The UTF-8 form of Java's UTF-16 text; a lone surrogate becomes U+FFFD.
string toUtf8(scope const(wchar)[] text) pure nothrow
{
    char[] result;
    result.reserve(text.length);
    for (size_t i = 0; i < text.length; i++)
    {
        dchar c = text[i];
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length && text[i + 1] >= 0xDC00 && text[i + 1] <= 0xDFFF)
            c = 0x10000 + ((c - 0xD800) << 10) + (text[++i] - 0xDC00);
        else if (c >= 0xD800 && c <= 0xDFFF)
            c = 0xFFFD;
        if (c < 0x80)
            result ~= cast(char) c;
        else if (c < 0x800)
        {
            result ~= cast(char)(0xC0 | (c >> 6));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
        else if (c < 0x10000)
        {
            result ~= cast(char)(0xE0 | (c >> 12));
            result ~= cast(char)(0x80 | ((c >> 6) & 0x3F));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
        else
        {
            result ~= cast(char)(0xF0 | (c >> 18));
            result ~= cast(char)(0x80 | ((c >> 12) & 0x3F));
            result ~= cast(char)(0x80 | ((c >> 6) & 0x3F));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
    }
    return result.idup;
}

/// Java's `String.hashCode` of UTF-16 text.
int javaHashCode(scope const(wchar)[] text) pure nothrow @nogc
{
    int h;
    foreach (c; text)
        h = 31 * h + c;
    return h;
}

/// Java's `String.compareTo` of UTF-16 texts: the difference of the first differing units, else of the lengths.
int javaCompareTo(scope const(wchar)[] a, scope const(wchar)[] b) pure nothrow @nogc
{
    const n = a.length < b.length ? a.length : b.length;
    foreach (i; 0 .. n)
        if (a[i] != b[i])
            return a[i] - b[i];
    return cast(int) a.length - cast(int) b.length;
}

unittest
{
    assert(toUtf16("a\u00E9\u4E2D\U0001F600") == "a\u00E9\u4E2D\U0001F600"w);
    assert(toUtf8("a\u00E9\u4E2D\U0001F600"w) == "a\u00E9\u4E2D\U0001F600");
    assert(javaHashCode("abc"w) == 96_354);
    assert(javaCompareTo("ab"w, "abc"w) == -1);
    assert(javaCompareTo("\uFFFF"w, "\U0001F600"w) > 0);
}
