/++
`java.text` (clean room, from the Java SE specification): the `MessageFormat` and `NumberFormat` subset that Spring's
`MessageSource` renders messages with, and the `DateFormat` family (`SimpleDateFormat`, `ParsePosition`,
`ParseException`, in flint.java.text.simpledateformat) that Jackson's `StdDateFormat` delegates to.

`MessageFormat` supports Java's quoting (`''` for a quote, `'...'` for literal text, braces included) and the
format elements `{n}`, `{n,number}` and `{n,number,integer}`; other element types format the argument as `{n}`
does. An argument is formatted as Java does: a number with the locale's `NumberFormat` (its `DecimalFormat`
pattern and symbols from the locale provider engine), a string as is, null as `null`, anything else by its
`toString`. An index without an argument stays as `{n}`.
+/
module flint.java.text;

import flint.engine.aot.any : Any;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.util.locale : Locale;
public import flint.java.text.simpledateformat : DateFormat, ParseException, ParsePosition, SimpleDateFormat;

@safe:

/++
Java's `NumberFormat.getInstance(locale)` and `getIntegerInstance(locale)`: the `DecimalFormat` of the locale's
decimal pattern (`NumberPatterns[0]`) and `DecimalFormatSymbols`, as `NumberFormatProviderImpl` makes it, read
from the locale provider engine (flint:java-locale) with the locale's `nu` numbering system, else its `rg` region
override. It formats as `DecimalFormat.format(long)` and `format(double)` do: the grouping size, the minimum
integer and the fraction digits of the pattern, half-even rounding of the double's shortest decimal digits, the
locale's separators and digits, its minus text in the negative affix, its NaN and infinity texts.

Root and English, and without a registered data set every locale java.base serves from them, read no table
(`formatCommonData`); other locales read the tables of the registered set (D-JDK-12). A numbering system whose
digits lie outside the Basic Multilingual Plane, which Java writes as lone UTF-16 surrogates, throws
`UnsupportedOperationException`.
+/
struct NumberFormat
{
    import flint.java.text.internal.decimalfixed : DecimalFixedPattern;
    import flint.java.text.internal.decimalformatsymbols : DecimalSymbolData;

    private DecimalSymbolData symbols;
    private DecimalFixedPattern pattern;

    /// The general-purpose format of `locale`.
    static NumberFormat getInstance(const Locale locale = Locale.getDefault())
    {
        return forLocale(locale, false);
    }

    /// The integer format of `locale`: no fraction digits, rounding half-even.
    static NumberFormat getIntegerInstance(const Locale locale = Locale.getDefault())
    {
        return forLocale(locale, true);
    }

    // NumberFormatProviderImpl.getInstance(locale, NUMBERSTYLE or INTEGERSTYLE).
    private static NumberFormat forLocale(const Locale locale, bool integer)
    {
        import flint.java.text.internal.decimalformatsymbols : bodySymbolsEncodable;
        import flint.java.util.internal.locale.provider : LocaleId, decimalFormatSymbolsData,
            numberPatterns, regionOverride;

        const nu = locale.getUnicodeLocaleType("nu");
        const system = nu.isNull ? null : nu.get;
        char[2] buffer;
        const(char)[] region;
        if (system is null)
        {
            const rg = locale.getUnicodeLocaleType("rg");
            region = rg.isNull ? null : regionOverride(rg.get, buffer);
        }
        scope id = LocaleId.of(locale);
        if (region !is null)
            id.region = region;
        NumberFormat format;
        const elements = decimalFormatSymbolsData(id, system);
        const patterns = numberPatterns(id, system);
        assert(elements.length >= 11 && patterns.length >= 1, "NumberElements, NumberPatterns");
        format.symbols.decimalSeparator = firstUnit(elements[0]);
        format.symbols.groupingSeparator = firstUnit(elements[1]);
        format.symbols.zeroDigit = firstUnit(elements[4]);
        format.symbols.infinity = elements[9];
        format.symbols.nan = elements[10];
        if (!bodySymbolsEncodable(format.symbols))
        {
            import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

            throw new UnsupportedOperationException("The digits of " ~ locale.toString()
                    ~ " lie outside the Basic Multilingual Plane, which Java writes as lone surrogates");
        }
        format.applyPattern(patterns[0], elements[6]);
        if (integer)
        {
            format.pattern.setMaximumFractionDigits(0);
            format.pattern.decimalSeparatorAlwaysShown = false;
        }
        return format;
    }

    /// `value` as `DecimalFormat.format(long)` writes it.
    string format(long value) const pure nothrow
    {
        import flint.java.text.internal.decimalfixed : renderDecimalLong;

        char[64] stack = void;
        const required = renderDecimalLong(value, pattern, symbols, stack[]);
        if (required <= stack.length)
            return stack[0 .. required].idup;
        auto heap = new char[](required);
        renderDecimalLong(value, pattern, symbols, heap);
        return heap.idup;
    }

    /// `value` as `DecimalFormat.format(double)` writes it.
    string format(double value) const pure nothrow
    {
        import flint.java.text.internal.decimalfixedbinary : tryRenderDecimalDouble;

        union Bits
        {
            double value;
            ulong bits;
        }

        Bits number;
        number.value = value;
        char[64] stack = void;
        size_t required;
        if (!tryRenderDecimalDouble(number.bits, pattern, symbols, stack[], required))
            return "0";
        if (required <= stack.length)
            return stack[0 .. required].idup;
        auto heap = new char[](required);
        tryRenderDecimalDouble(number.bits, pattern, symbols, heap, required);
        return heap.idup;
    }

    // DecimalFormat.applyPattern for the decimal patterns of the locale data: a prefix, the digits ('#', '0', ','
    // and '.'), a suffix, and an optional negative subpattern whose affixes replace the default (the minus text
    // before the positive prefix). A '-' in an affix is the locale's minus text.
    private void applyPattern(string text, string minusText) pure nothrow
    {
        size_t separator = text.length;
        foreach (i, c; text)
            if (c == ';')
            {
                separator = i;
                break;
            }
        string positiveSuffix;
        const positivePrefix = parsePositive(text[0 .. separator], minusText, positiveSuffix);
        pattern.positive.prefix = positivePrefix;
        pattern.positive.suffix = positiveSuffix;
        if (separator == text.length)
        {
            pattern.negative.prefix = minusText ~ positivePrefix;
            pattern.negative.suffix = positiveSuffix;
            return;
        }
        string suffix;
        pattern.negative.prefix = affixes(text[separator + 1 .. $], minusText, suffix);
        pattern.negative.suffix = suffix;
    }

    private string parsePositive(string text, string minusText, out string suffix) pure nothrow
    {
        size_t start;
        while (start < text.length && !isPatternDigit(text[start]))
            ++start;
        size_t end = start;
        while (end < text.length && isPatternDigit(text[end]))
            ++end;
        const digits = text[start .. end];
        uint integerZeros;
        uint sinceGrouping;
        bool grouped;
        bool fraction;
        uint fractionDigits;
        uint fractionZeros;
        foreach (c; digits)
        {
            if (c == '.')
                fraction = true;
            else if (c == ',')
            {
                grouped = true;
                sinceGrouping = 0;
            }
            else if (fraction)
            {
                ++fractionDigits;
                fractionZeros += c == '0';
            }
            else
            {
                ++sinceGrouping;
                integerZeros += c == '0';
            }
        }
        pattern.groupingSize = grouped ? sinceGrouping : 0;
        pattern.minimumIntegerDigits = integerZeros;
        pattern.maximumFractionDigits = fractionDigits;
        pattern.minimumFractionDigits = fractionZeros;
        suffix = expand(text[end .. $], minusText);
        return expand(text[0 .. start], minusText);
    }

    // The prefix and suffix of a negative subpattern; its digits are the positive one's.
    private static string affixes(string text, string minusText, out string suffix) pure nothrow
    {
        size_t start;
        while (start < text.length && !isPatternDigit(text[start]))
            ++start;
        size_t end = start;
        while (end < text.length && isPatternDigit(text[end]))
            ++end;
        suffix = expand(text[end .. $], minusText);
        return expand(text[0 .. start], minusText);
    }

    private static string expand(string affix, string minusText) pure nothrow
    {
        string result;
        foreach (c; affix)
            if (c == '-')
                result ~= minusText;
            else
                result ~= c;
        return result;
    }

    private static bool isPatternDigit(char c) pure nothrow @nogc
    {
        return c == '#' || c == '0' || c == ',' || c == '.';
    }

    // Java's String.charAt(0): the first UTF-16 unit.
    private static wchar firstUnit(string text) pure nothrow @nogc
    {
        if (!text.length)
            return wchar.init;
        const lead = text[0];
        if (lead < 0x80)
            return lead;
        uint point;
        size_t width;
        if ((lead & 0xE0) == 0xC0)
        {
            point = lead & 0x1F;
            width = 2;
        }
        else if ((lead & 0xF0) == 0xE0)
        {
            point = lead & 0x0F;
            width = 3;
        }
        else
        {
            point = lead & 0x07;
            width = 4;
        }
        foreach (c; text[1 .. width < text.length ? width : text.length])
            point = (point << 6) | (c & 0x3F);
        return point > 0xFFFF ? cast(wchar)(0xD800 + ((point - 0x10000) >> 10)) : cast(wchar) point;
    }
}

/// Java's `MessageFormat`: a pattern with `{n}` arguments.
final class MessageFormat
{
    private string pattern;
    private Locale locale;

    /// A format for `pattern` in `locale`. Throws `IllegalArgumentException` for an unmatched brace.
    this(string pattern, Locale locale = Locale.getDefault())
    {
        this.pattern = pattern;
        this.locale = locale;
        validate(pattern);
    }

    /// The pattern.
    string toPattern() const pure nothrow @nogc
    {
        return pattern;
    }

    /// The locale.
    Locale getLocale() const pure nothrow @nogc
    {
        return locale;
    }

    /// `MessageFormat.format(pattern, arguments)`.
    static string format(string pattern, Any[] arguments...)
    {
        return new MessageFormat(pattern).format(arguments.dup);
    }

    /// The pattern with `arguments` substituted.
    string format(Any[] arguments)
    {
        string result;
        bool quoted;
        size_t i;
        while (i < pattern.length)
        {
            const c = pattern[i];
            if (c == '\'')
            {
                if (i + 1 < pattern.length && pattern[i + 1] == '\'')
                {
                    result ~= '\'';
                    i += 2;
                    continue;
                }
                quoted = !quoted;
                i++;
            }
            else if (c == '{' && !quoted)
            {
                const end = closingBrace(pattern, i);
                result ~= element(pattern[i + 1 .. end], arguments);
                i = end + 1;
            }
            else
            {
                result ~= c;
                i++;
            }
        }
        return result;
    }

    private string element(string body, Any[] arguments)
    {
        string[] parts;
        size_t start;
        foreach (j, c; body)
            if (c == ',' && parts.length < 2)
            {
                parts ~= trim(body[start .. j]);
                start = j + 1;
            }
        parts ~= trim(body[start .. $]);
        const index = parseIndex(parts[0]);
        if (index >= arguments.length)
            return "{" ~ parts[0] ~ "}";
        auto argument = arguments[index];
        if (parts.length >= 2 && parts[1] == "number")
        {
            const integer = parts.length == 3 && parts[2] == "integer";
            return formatNumber(argument, integer
                    ? NumberFormat.getIntegerInstance(locale) : NumberFormat.getInstance(locale));
        }
        return formatArgument(argument);
    }

    private string formatArgument(Any argument)
    {
        if (argument.isNull)
            return "null";
        const type = argument.typeName;
        if (type == "string")
            return argument.get!string;
        if (isNumber(type))
            return formatNumber(argument, NumberFormat.getInstance(locale));
        return argument.toString();
    }

    private static string formatNumber(Any argument, NumberFormat format)
    {
        switch (argument.typeName)
        {
        case "double", "float", "real":
            return format.format(argument.get!double);
        case "byte", "short", "int", "long", "ubyte", "ushort", "uint":
            return format.format(argument.get!long);
        case "ulong":
            return format.format(cast(long) argument.get!ulong);
        default:
            return argument.isNull ? "null" : argument.toString();
        }
    }

    private static bool isNumber(string type) pure nothrow @nogc
    {
        switch (type)
        {
        case "byte", "short", "int", "long", "ubyte", "ushort", "uint", "ulong", "float",
                "double", "real":
                return true;
        default:
            return false;
        }
    }

    private static size_t parseIndex(string text)
    {
        if (!text.length)
            throw new IllegalArgumentException("can't parse argument number: " ~ text);
        size_t index;
        foreach (c; text)
        {
            if (c < '0' || c > '9')
                throw new IllegalArgumentException("can't parse argument number: " ~ text);
            index = index * 10 + (c - '0');
        }
        return index;
    }

    private static size_t closingBrace(string pattern, size_t open)
    {
        int depth;
        foreach (j; open .. pattern.length)
        {
            if (pattern[j] == '{')
                depth++;
            else if (pattern[j] == '}' && --depth == 0)
                return j;
        }
        throw new IllegalArgumentException("Unmatched braces in the pattern.");
    }

    private static void validate(string pattern)
    {
        bool quoted;
        size_t i;
        while (i < pattern.length)
        {
            if (pattern[i] == '\'')
            {
                if (i + 1 < pattern.length && pattern[i + 1] == '\'')
                    i++;
                else
                    quoted = !quoted;
            }
            else if (pattern[i] == '{' && !quoted)
            {
                const end = closingBrace(pattern, i);
                parseIndex(trim(pattern[i + 1 .. end].length && indexOfComma(pattern[i + 1 .. end]) >= 0
                        ? pattern[i + 1 .. i + 1 + indexOfComma(pattern[i + 1 .. end])] : pattern[i + 1 .. end]));
                i = end;
            }
            i++;
        }
    }

    private static ptrdiff_t indexOfComma(string text) pure nothrow @nogc
    {
        foreach (j, c; text)
            if (c == ',')
                return j;
        return -1;
    }

    private static string trim(string text) pure nothrow @nogc
    {
        size_t start, end = text.length;
        while (start < end && text[start] == ' ')
            start++;
        while (end > start && text[end - 1] == ' ')
            end--;
        return text[start .. end];
    }
}
