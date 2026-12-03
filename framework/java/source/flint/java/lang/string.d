/// Java SE 21 `java.lang.String` statics and `String.valueOf`. The package module `flint.java.lang` re-exports it, so
/// `import flint.java.lang : String` keeps working.
module flint.java.lang.string;

import flint.engine.aot.any : Any;
import flint.engine.aot.name : CanonicalName;
import flint.engine.aot.objects : objectToString;

@safe:

/++
Java's `String` statics that have no D counterpart: `String.format`. A `string` is Java's `String` (R14); this
struct only namespaces the static methods, so `String.format(template, name)` reads as in Java.
+/
@CanonicalName("flint.java.lang.String")
struct String
{
    @disable this();

    /// `String.format(format, args...)`: Java's `Formatter` syntax (`flint.java.util.formatter`). The arguments
    /// are boxed on the stack and formatted by one non-template engine (rule R7), not by `std.format`.
    static string format(Args...)(string format, Args args)
    {
        import flint.java.util.formatter : formatJava;

        Any[Args.length] boxed;
        static foreach (i; 0 .. Args.length)
            boxed[i] = Any.of(args[i]);
        return formatJava(format, boxed[]);
    }
}

/// Java's `String.valueOf`: `"null"` for null, decimal numbers, `true`/`false`, and `toString()` otherwise.
string valueOf(T)(T value)
{
    static if (is(T == class) || is(T == interface))
        return objectToString(cast(Object) value);
    else static if (is(T : const(char)[]))
        return value is null ? "null" : value.idup;
    else static if (is(T == bool))
        return value ? "true" : "false";
    else static if (is(T == float))
        return floatToString(value);
    else static if (__traits(isFloating, T))
        return doubleToString(value);
    else static if (is(T == struct) && is(typeof(value.toString()) : string))
        return value.toString(); // not std.conv, whose struct path instantiates all of std.format
    else static if (is(T : const(string)[]))
    {
        import flint.java.internal.stringliteral : stringArrayLiteral;

        // Keep the compiler's idup instance in the caller so it does not pull unrelated Java archive members.
        return stringArrayLiteral(value).idup;
    }
    else
        return scalarValueOf(value);
}

// `valueOf` for the remaining scalars, through flint.engine.aot.text rather than std.conv (ADR-030 section 5).
private string scalarValueOf(T)(T value)
{
    import flint.engine.aot.text : decimal, enumName, utf8;

    static if (is(T Base == enum) && __traits(isIntegral, Base))
        return enumName(value);
    else static if (is(immutable T == immutable char))
    {
        string unit = [value]; // the code unit as it is, as std.conv appends it
        return unit;
    }
    else static if (is(immutable T == immutable wchar) || is(immutable T == immutable dchar))
    {
        const text = utf8(value);
        return text is null ? "\uFFFD" : text;
    }
    else static if (__traits(isIntegral, T) && __traits(isUnsigned, T))
        return decimal(cast(ulong) value);
    else static if (__traits(isIntegral, T))
        return decimal(cast(long) value);
    else
    {
        // The few types no Flint path formats (pointers, non-string arrays, non-integral enums) still go through
        // std.conv, which stays in the package module, the one place the closure baseline admits it. Only these
        // instances import it, so no other user of this leaf links the aggregate.
        static import flint.java.lang;

        return flint.java.lang.conventionalText(value);
    }
}

/// Java's `Double.toString` (JDK 19 and later): the shortest round-trip digits in the JDK's layout, from
/// `flint.serde.java_number` (checked against OpenJDK 21).
string doubleToString(double value) pure nothrow
{
    import flint.serde.java_number : javaDoubleString;

    return javaDoubleString(value);
}

/// Java's `Float.toString`.
string floatToString(float value) pure nothrow
{
    import flint.serde.java_number : javaFloatString;

    return javaFloatString(value);
}

package(flint) string decimal(long value) pure nothrow
{
    if (value == 0)
        return "0";
    const negative = value < 0;
    ulong magnitude = negative ? -(cast(ulong) value) : cast(ulong) value;
    char[20] buffer;
    size_t position = buffer.length;
    while (magnitude)
    {
        buffer[--position] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    return (negative ? "-" : "") ~ buffer[position .. $].idup;
}
/// Java's `String.hashCode`: `s[0]*31^(n-1) + ... + s[n-1]` over UTF-16 code units.
int stringHashCode(scope const(char)[] s) pure nothrow @nogc
{
    int h;
    size_t i;
    while (i < s.length)
    {
        dchar c = s[i];
        size_t width = 1;
        if (c >= 0x80)
        {
            if ((c & 0xE0) == 0xC0 && i + 1 < s.length)
            {
                c = ((c & 0x1F) << 6) | (s[i + 1] & 0x3F);
                width = 2;
            }
            else if ((c & 0xF0) == 0xE0 && i + 2 < s.length)
            {
                c = ((c & 0x0F) << 12) | ((s[i + 1] & 0x3F) << 6) | (s[i + 2] & 0x3F);
                width = 3;
            }
            else if ((c & 0xF8) == 0xF0 && i + 3 < s.length)
            {
                c = ((c & 0x07) << 18) | ((s[i + 1] & 0x3F) << 12) | ((s[i + 2] & 0x3F) << 6) | (s[i + 3] & 0x3F);
                width = 4;
            }
        }
        if (c >= 0x10000)
        {
            h = 31 * h + cast(int)(0xD800 + ((c - 0x10000) >> 10));
            h = 31 * h + cast(int)(0xDC00 + ((c - 0x10000) & 0x3FF));
        }
        else
            h = 31 * h + cast(int) c;
        i += width;
    }
    return h;
}
