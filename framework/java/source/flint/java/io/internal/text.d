/// Helpers shared by the `flint.java.io` leaves; not public API.
module flint.java.io.internal.text;

@safe:

package(flint.java.io) void putCodePoint(scope char[] output, ref size_t used, int codePoint) pure nothrow @nogc
{
    if (codePoint >= 0xD800 && codePoint <= 0xDFFF)
        codePoint = 0xFFFD; // an unpaired surrogate has no UTF-8 form
    if (codePoint < 0x80)
        output[used++] = cast(char) codePoint;
    else if (codePoint < 0x800)
    {
        output[used++] = cast(char)(0xC0 | (codePoint >> 6));
        output[used++] = cast(char)(0x80 | (codePoint & 0x3F));
    }
    else if (codePoint < 0x10000)
    {
        output[used++] = cast(char)(0xE0 | (codePoint >> 12));
        output[used++] = cast(char)(0x80 | ((codePoint >> 6) & 0x3F));
        output[used++] = cast(char)(0x80 | (codePoint & 0x3F));
    }
    else
    {
        output[used++] = cast(char)(0xF0 | (codePoint >> 18));
        output[used++] = cast(char)(0x80 | ((codePoint >> 12) & 0x3F));
        output[used++] = cast(char)(0x80 | ((codePoint >> 6) & 0x3F));
        output[used++] = cast(char)(0x80 | (codePoint & 0x3F));
    }
}

// The UTF-8 encoding of the UTF-16 `units`. Adjacent high and low surrogates form one supplementary code point; a
// lone half is U+FFFD (R14).
package(flint.java.io) string utf16ToUtf8(scope const(wchar)[] units) pure nothrow
{
    if (units.length == 0)
        return null;
    char[] encoded = new char[units.length * 3]; // three bytes per BMP unit is the worst case
    size_t n;
    size_t i;
    while (i < units.length)
    {
        const uint unit = units[i++];
        dchar c;
        if (unit >= 0xD800 && unit <= 0xDBFF && i < units.length && units[i] >= 0xDC00 && units[i] <= 0xDFFF)
            c = cast(dchar)(0x10000 + ((unit - 0xD800) << 10) + (units[i++] - 0xDC00));
        else if (unit >= 0xD800 && unit <= 0xDFFF)
            c = 0xFFFD;
        else
            c = cast(dchar) unit;
        if (c < 0x80)
            encoded[n++] = cast(char) c;
        else if (c < 0x800)
        {
            encoded[n++] = cast(char)(0xC0 | (c >> 6));
            encoded[n++] = cast(char)(0x80 | (c & 0x3F));
        }
        else if (c < 0x10000)
        {
            encoded[n++] = cast(char)(0xE0 | (c >> 12));
            encoded[n++] = cast(char)(0x80 | ((c >> 6) & 0x3F));
            encoded[n++] = cast(char)(0x80 | (c & 0x3F));
        }
        else
        {
            encoded[n++] = cast(char)(0xF0 | (c >> 18));
            encoded[n++] = cast(char)(0x80 | ((c >> 12) & 0x3F));
            encoded[n++] = cast(char)(0x80 | ((c >> 6) & 0x3F));
            encoded[n++] = cast(char)(0x80 | (c & 0x3F));
        }
    }
    return encoded[0 .. n].idup;
}
