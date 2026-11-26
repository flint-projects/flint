/++
Compiled SpEL for method-level expressions (AOT contract 3, section 9.1).

Flint AOT compiles each SpEL-valued attribute of a method's merged annotations (`@Cacheable(key)`,
`@PreAuthorize`, `@EventListener(condition)`, ...) to a typed D function over an `EvaluationContext`. The runtime
that applies the annotation builds the context over the invocation or event and calls `evaluate`.
+/
module flint.engine.aot.expression;

import flint.engine.aot.any : Any;

@safe:

/// What a compiled expression reads: the invocation's arguments and result, beans, placeholders and root functions.
interface EvaluationContext
{
    /// `#p0`, `#a0` or `#name`: the boxed argument at `index`.
    Any argument(size_t index);
    /// `#result`: the method's result; `Any.init` before the call.
    Any result();
    /// `#root.methodName`.
    string methodName();
    /// A root function such as `hasRole('A')`, `hasAnyRole`, `hasAuthority` or `isAuthenticated()`.
    Any rootFunction(string name, scope Any[] arguments);
    /// A root property such as `authentication`, `principal`, or an event root's `event`.
    Any rootProperty(string name);
    /// `@name`: the bean named `name`.
    Object bean(string name);
    /// `${...}` inside `#{...}`: the resolved placeholder text.
    string placeholder(string text);
}

/// An expression compiled by Flint AOT.
alias CompiledExpression = Any function(EvaluationContext context) @safe;

/// A compiled expression's evaluation failure, with Spring's `SpelMessage` code and text (`EL1026E: ...`); code 0
/// for a Java exception the interpreter would let through (`StringIndexOutOfBoundsException`). The SpEL API layer
/// translates it into `SpelEvaluationException`.
final class CompiledSpelException : Exception
{
    /// `SpelMessage`'s code: 1026 is STRING_INDEX_OUT_OF_BOUNDS, 1001 TYPE_CONVERSION_ERROR.
    int code;

    ///
    this(int code, string message, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
        this.code = code;
    }
}

/// Java's `String.length()`: the UTF-16 units of `text`, a supplementary character counting two and each malformed
/// group one (`utf16UnitAt`).
int spelLength(string text) pure nothrow @nogc
{
    import flint.engine.aot.text : utf16UnitAt;

    size_t units;
    cast(void) utf16UnitAt(text, size_t.max, units);
    return cast(int) units;
}

unittest
{
    assert(spelLength("") == 0 && spelLength("abc") == 3);
    assert(spelLength("\u00E9\u20AC") == 2 && spelLength("x\U0001F600y") == 4); // é € is 2; x 😀 y is 4
}

/++
SpEL's `array[index]`, as Spring's `Indexer` reads an array: the element at `index`, which has already been truncated
toward zero. Past the end, EL1024E; a negative index fails as Java's array access does; an index outside `int` is a
conversion error (EL1001E). The array is evaluated once; the check is `spelCheckIndex`, compiled once.
+/
inout(E) spelArrayElement(E)(return scope inout(E)[] array, long index)
{
    spelCheckIndex(array.length, index);
    return array[cast(size_t) index];
}

/// `spelArrayElement`'s check, out of the template: throws unless `0 <= index < length` and `index` fits an `int`.
void spelCheckIndex(size_t length, long index)
{
    import flint.engine.aot.text : decimal;

    if (index < int.min || index > int.max)
        throw new CompiledSpelException(1001,
                "EL1001E: Type conversion problem, cannot convert from java.lang.Long " ~ "to java.lang.Integer");
    if (index < 0)
        throw new CompiledSpelException(0, "Index " ~ decimal(index) ~ " out of bounds for length " ~ decimal(length));
    if (index >= length)
        throw new CompiledSpelException(1024,
                "EL1024E: The array has '" ~ decimal(length) ~ "' elements, index '" ~ decimal(index) ~ "' is invalid");
}

unittest
{
    const values = [10, 20, 30];
    assert(spelArrayElement(values, 1) == 20 && spelArrayElement(values, 2) == 30);
    string message(long index)
    {
        try
            cast(void) spelArrayElement(values, index);
        catch (CompiledSpelException e)
            return e.msg;
        return null;
    }

    assert(message(3) == "EL1024E: The array has '3' elements, index '3' is invalid");
    assert(message(-1) == "Index -1 out of bounds for length 3");
    assert(message(cast(long) int.max + 1).length > 0);
}

/++
SpEL's `text[index]`: the UTF-16 unit at `index`, as a one-character string, as Spring's `StringIndexingValueRef`
reads it (`utf16UnitAt`: either half of a supplementary character reads as U+FFFD). The index has already been
truncated toward zero, as Spring's Number-to-Integer conversion does. Past the end, EL1026E. A negative index fails
in Java's `charAt`, and an index outside `int` in the conversion (EL1001E).
+/
string spelStringIndex(string text, long index)
{
    import flint.engine.aot.text : decimal, utf16UnitAt;

    if (index < int.min || index > int.max)
        throw new CompiledSpelException(1001,
                "EL1001E: Type conversion problem, cannot convert from java.lang.Long " ~ "to java.lang.Integer");
    size_t units;
    if (index >= 0)
        if (auto unit = utf16UnitAt(text, cast(size_t) index, units))
            return unit;
    if (index < 0)
        cast(void) utf16UnitAt(text, size_t.max, units);
    if (index < 0)
        throw new CompiledSpelException(0, "Index " ~ decimal(index) ~ " out of bounds for length " ~ decimal(units));
    throw new CompiledSpelException(1026,
            "EL1026E: The string has '" ~ decimal(units) ~ "' characters, index '" ~ decimal(index) ~ "' is invalid");
}

unittest
{
    assert(spelStringIndex("abc", 1) == "b");
    assert(spelStringIndex("x\U0001F600y", 1) == "\uFFFD" && spelStringIndex("x\U0001F600y", 3) == "y");
    string message(long index)
    {
        try
            cast(void) spelStringIndex("abc", index);
        catch (CompiledSpelException e)
            return e.msg;
        return null;
    }

    assert(message(3) == "EL1026E: The string has '3' characters, index '3' is invalid");
    assert(message(-1) == "Index -1 out of bounds for length 3");
    assert(message(cast(long) int.max + 1)
            == "EL1001E: Type conversion problem, cannot convert from java.lang.Long " ~ "to java.lang.Integer");
}

/++
A `double` literal of compiled SpEL, opaque to constant folding. DMD folds floating-point constants at 80-bit
precision, so a folded `0.1 + 0.2` would print as 0.3 instead of Java's 0.30000000000000004. Every real literal goes
through this call, so each operation on it runs at run time in IEEE double, one rounding per operation as in Java.
+/
pragma(inline, false) double spelDouble(double value) pure nothrow @nogc
{
    return value;
}

/++
SpEL's `^` on integer operands (`OpPower`): Java's `(long) Math.pow(base, exponent)`. The power is computed in
`double`, so a negative exponent truncates toward zero (`2 ^ -1` is 0, `1 ^ -5` is 1), and the conversion saturates
as Java's `d2l` does: NaN is 0, and a result beyond `long`'s range is `long.max` or `long.min`. D's integer `^^`
would instead wrap on overflow and reject a negative exponent.
+/
long spelPowLong(long base, long exponent) pure nothrow @nogc
{
    // Computed exactly in integers (no Phobos: std.math's pow pulls a heavy object into every link, S-9), then put
    // through double as Java's result is, so a power beyond 2^53 rounds as Math.pow's double does.
    if (exponent < 0)
        return negativePower(base, exponent);
    const power = exactPower(base, exponent);
    if (power.overflow)
        return base < 0 && exponent % 2 ? long.min : long.max;
    const result = power.value;
    if (result >= -(1L << 53) && result <= 1L << 53)
        return result;
    const rounded = cast(double) result;
    if (rounded >= 0x1p63)
        return long.max;
    return rounded <= -0x1p63 ? long.min : cast(long) rounded;
}

// `(long) Math.pow(base, exponent)` for a negative exponent: 1 and -1 keep a unit result; 0 gives Infinity, which
// saturates; any other base gives a fraction that truncates to 0.
private long negativePower(long base, long exponent) pure nothrow @nogc
{
    if (base == 1)
        return 1;
    if (base == -1)
        return exponent % 2 ? -1 : 1;
    return base == 0 ? long.max : 0;
}

// `base` to the non-negative `exponent` by squaring, or `overflow` once a product leaves `long`'s range.
private struct Power
{
    long value;
    bool overflow;
}

// ditto
private Power exactPower(long base, long exponent) pure nothrow @nogc
{
    import core.checkedint : muls;

    Power power = Power(1, false);
    long factor = base;
    for (ulong remaining = exponent; remaining; remaining >>= 1)
    {
        if (remaining & 1)
            power.value = muls(power.value, factor, power.overflow);
        if (remaining > 1)
            factor = muls(factor, factor, power.overflow);
        if (power.overflow)
            break;
    }
    return power;
}

/++
SpEL's ordering of strings (`<`, `<=`, `>`, `>=`): the sign of Java's `String.compareTo`, which compares UTF-16 code
units. That is code point order, except that a supplementary character (a surrogate pair, lead unit
U+D800..U+DBFF) sorts before U+E000..U+FFFF, where D's operators, comparing UTF-8 bytes, put it after. Malformed
UTF-8 reads as U+FFFD, as `flint.engine.aot.text.decodeUtf8` reads it.
+/
int spelCompareStrings(scope const(char)[] a, scope const(char)[] b) pure nothrow @nogc
{
    import flint.engine.aot.text : decodeUtf8;

    // The first UTF-16 unit of `c`, and the second for a supplementary character (0 otherwise).
    static uint lead(dchar c) pure nothrow @nogc
    {
        return c < 0x10000 ? c : 0xD800 + ((c - 0x10000) >> 10);
    }

    static uint trail(dchar c) pure nothrow @nogc
    {
        return c < 0x10000 ? 0 : 0xDC00 + ((c - 0x10000) & 0x3FF);
    }

    size_t i, j;
    while (i < a.length && j < b.length)
    {
        const x = decodeUtf8(a, i), y = decodeUtf8(b, j);
        if (x == y)
            continue;
        if (lead(x) != lead(y))
            return lead(x) < lead(y) ? -1 : 1;
        // Same lead unit: both supplementary (a BMP character's lead is itself, never a surrogate).
        return trail(x) < trail(y) ? -1 : 1;
    }
    return i < a.length ? 1 : j < b.length ? -1 : 0;
}

/// `false`, having evaluated `value`: a compiled comparison of a number or boolean with SpEL's `null` (never equal,
/// and ordered after it), which still evaluates its operand as Spring does.
bool spelIsNull(T)(T) pure nothrow @nogc if (__traits(isArithmetic, T))
{
    return false;
}

/// SpEL's Elvis over a runtime value: `fallback` (evaluated only then) when `value` is null or an empty string,
/// else `value`, as Spring's `Elvis.getValueInternal`.
Any spelElvis(Any value, lazy Any fallback)
{
    if (value.isNull || (value.holds!string && value.get!string.length == 0))
        return fallback;
    return value;
}

/// The `float` counterpart of `spelDouble`, for a literal with the `f` suffix.
pragma(inline, false) float spelFloat(float value) pure nothrow @nogc
{
    return value;
}

unittest
{
    // What Java computes: one double rounding per operation (sol-template's parity corpus).
    assert(spelDouble(0.1) + spelDouble(0.2) == 0.30000000000000004);
    assert(spelDouble(0.1) + spelDouble(0.2) != 0.3);
    const float sum = spelFloat(0.1f) + spelFloat(0.2f);
    assert(sum == 0.3f); // Java's 0.1f + 0.2f is 0.3f, rounded once to float
}

@("spelCompareStrings orders by UTF-16 code units, as String.compareTo")
unittest
{
    static assert(is(typeof(&spelCompareStrings) : int function(scope const(char)[],
            scope const(char)[]) pure nothrow @nogc @safe));
    assert(spelCompareStrings("abc", "abd") < 0 && spelCompareStrings("abd", "abc") > 0);
    assert(spelCompareStrings("abc", "abc") == 0 && spelCompareStrings("", "") == 0);
    assert(spelCompareStrings("ab", "abc") < 0 && spelCompareStrings("abc", "ab") > 0);
    // A surrogate pair (U+1F600) sorts before U+E000 in UTF-16, after it in UTF-8 and code point order.
    assert(spelCompareStrings("\U0001F600", "\uE000") < 0);
    assert("\U0001F600" > "\uE000");
    // Below the surrogate range, both agree.
    assert(spelCompareStrings("\U0001F600", "\uD7FF") > 0);
    assert(spelCompareStrings("\U0001F600", "\U0001F601") < 0);
    assert(spelCompareStrings("é", "z") > 0);
}

@("spelPowLong is Java's (long) Math.pow: truncation toward zero, saturation, NaN to 0")
unittest
{
    static assert(is(typeof(&spelPowLong) : long function(long, long) pure nothrow @nogc @safe));
    assert(spelPowLong(2, 10) == 1024);
    assert(spelPowLong(-3, 3) == -27);
    assert(spelPowLong(2, -1) == 0);
    assert(spelPowLong(1, -5) == 1);
    assert(spelPowLong(-1, -3) == -1);
    assert(spelPowLong(0, 0) == 1);
    assert(spelPowLong(10, 30) == long.max);
    assert(spelPowLong(-10, 31) == long.min);
    assert(spelPowLong(2, 62) == 4_611_686_018_427_387_904L);
    // Beyond 2^53 the result goes through double, as Java's (long) Math.pow(3, 39) does: 3^39 is
    // 4,052,555,153,018,976,267, and the nearest double (spacing 512 there) is ...256. A literal, not a cast: DMD
    // would fold the cast at 80-bit precision and keep the exact value.
    assert(spelPowLong(3, 39) == 4_052_555_153_018_976_256L);
    assert(spelPowLong(2, 63) == long.max && spelPowLong(-2, 63) == long.min && spelPowLong(-2, 64) == long.max);
    assert(spelPowLong(0, -1) == long.max && spelPowLong(-1, -4) == 1 && spelPowLong(7, 0) == 1);
    assert(spelPowLong(-3, 3) == -27 && spelPowLong(10, 18) == 1_000_000_000_000_000_000L);
}

/// One SpEL-valued attribute of a method's merged annotations.
struct ExpressionSpec
{
    /// The annotation's fully qualified D name, as generated tables spell it.
    string annotation;
    /// The attribute holding the expression (`key`, `condition`, `unless`, `value`).
    string attribute;
    /// The expression's source text, for diagnostics.
    string source;
    /// The compiled expression.
    CompiledExpression evaluate;
}

/// Whether a condition's result means true: a `bool` true, or a string that reads `true` ignoring case
/// (Spring's `Boolean.TRUE.equals(value) || Boolean.parseBoolean(string)`).
bool isTrue(Any value)
{
    if (value.isNull)
        return false;
    if (value.typeName == "bool")
        return value.get!bool;
    if (value.typeName == "string")
    {
        const text = value.get!string;
        if (text.length != 4)
            return false;
        foreach (i, c; "true")
            if ((text[i] | 0x20) != c)
                return false;
        return true;
    }
    return false;
}

unittest
{
    assert(isTrue(Any.of(true)) && !isTrue(Any.of(false)) && !isTrue(Any.init));
    assert(isTrue(Any.of("TRUE")) && isTrue(Any.of("true")) && !isTrue(Any.of("yes")) && !isTrue(Any.of(1)));
}
