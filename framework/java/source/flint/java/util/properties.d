/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.properties;

import flint.engine.aot.any : Any;
import flint.engine.aot.descriptor : TypeKind;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals, statelessInstance;
import flint.java.lang : ClassCastException, IllegalArgumentException, IllegalStateException, IndexOutOfBoundsException, Iterable, NullPointerException, RuntimeException, System, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.stream : Stream;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
import flint.java.util.objects : Objects;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.rawmap : RawMap;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.collection : Collection;
import flint.java.util.list : List;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ArrayList, EmptyList, ImmutableList, UnmodifiableListIterator, isErasedListElement, isErasedElement, isListInterface, ErasedList, ErasedArrayList, ErasedUnmodifiableList, checkIndex;
import flint.java.util.hashset : HashSet, ErasedHashSet;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Properties

/++
Java's `Properties`: a persistent set of string properties, loaded from the `.properties` format with Java's rules:
`#` and `!` comments, `=`, `:` or whitespace separators, backslash line continuations, escapes (`\t`, `\n`, `\f`,
`\r`, `\uXXXX`, and `\` before any other character), and a missing key's value looked up in the `defaults`.
+/
class Properties : LinkedHashMap!(string, string)
{
    /// Properties consulted when a key is missing; may be null.
    protected Properties defaults;

    /// Empty properties.
    this() pure nothrow @nogc
    {
    }

    /// Empty properties with `defaults`.
    this(Properties defaults) pure nothrow @nogc
    {
        this.defaults = defaults;
    }

    /// The value of `key`, then the defaults' value; null when neither has it.
    string getProperty(string key)
    {
        if (containsKey(key))
            return get(key);
        return defaults is null ? null : defaults.getProperty(key);
    }

    /// The value of `key`, or `defaultValue`.
    string getProperty(string key, string defaultValue)
    {
        auto value = getProperty(key);
        return value is null ? defaultValue : value;
    }

    /// Set `key` to `value`; the previous value, or null.
    string setProperty(string key, string value)
    {
        // Canonical empty values remain present when the getter checks for a missing value.
        return put(key.length == 0 ? "" : key, value.length == 0 ? "" : value);
    }

    /// Every key, including the defaults' keys, in insertion order.
    Set!string stringPropertyNames()
    {
        auto result = new LinkedHashSet!string();
        if (defaults !is null)
            foreach (key; defaults.stringPropertyNames().toArray())
                result.add(key);
        foreach (key; keySet().toArray())
            result.add(key);
        result.freeze();
        return result;
    }

    /// Store these properties, preceded by `comments` (may be null) and a date comment, as ISO-8859-1 bytes,
    /// leaving `output` open. Java declares `IOException`; D has no checked exceptions (R8, D-8).
    void store(imported!"flint.java.io".OutputStream output, string comments)
    {
        if (output is null)
            throw new NullPointerException();
        auto text = render(comments, true);
        import flint.engine.aot.text : decodeUtf8;

        // The rendered text is ASCII or Latin-1, so each code point is one ISO-8859-1 byte.
        ubyte[] bytes;
        size_t position;
        while (position < text.length)
            bytes ~= cast(ubyte) decodeUtf8(text, position);
        output.write(bytes);
        output.flush();
    }

    /// Store these properties, preceded by `comments` (may be null) and a date comment. Java declares `IOException`;
    /// D has no checked exceptions (R8, D-8).
    void store(imported!"flint.java.io".Writer writer, string comments)
    {
        if (writer is null)
            throw new NullPointerException();
        writer.write(render(comments, false));
        writer.flush();
    }

    /// Java's `Properties.list(PrintWriter)`: `-- listing properties --`, then `key=value` for every own entry,
    /// without the defaults. A value over 40 UTF-16 units is cut to 37 units plus `...` (R14). Java's `Hashtable`
    /// order is unspecified; this writes insertion order. Values are written raw, not escaped as `store` does.
    void list(imported!"flint.java.io".PrintWriter output)
    {
        if (output is null)
            throw new NullPointerException();
        output.println("-- listing properties --");
        foreach (key; keySet().toArray())
        {
            auto value = get(key);
            string shown = value;
            if (value is null)
                shown = "null";
            else
            {
                const units = utf16Units(value);
                if (units.length > 40)
                    shown = rawUnits(units, 37) ~ "...";
            }
            output.println(key ~ "=" ~ shown);
        }
    }

    /// The first `count` UTF-16 units of `units` as UTF-8, with a surviving lone surrogate as U+FFFD (R14).
    private static string rawUnits(const(ushort)[] units, size_t count)
    {
        import flint.engine.aot.text : utf8;

        string result;
        size_t position;
        while (position < count)
        {
            const unit = units[position];
            dchar codePoint = unit;
            if (unit >= 0xd800 && unit <= 0xdbff && position + 1 < count && units[position + 1] >= 0xdc00
                    && units[position + 1] <= 0xdfff)
            {
                codePoint = 0x10000 + ((unit - 0xd800) << 10) + (units[position + 1] - 0xdc00);
                position += 2;
            }
            else
                position++;
            const encoded = utf8(codePoint);
            result ~= encoded is null ? "\uFFFD" : encoded;
        }
        return result;
    }

    /// The platform line separator, evaluated at compile time so linking this aggregate does not retain the
    /// `System` leaf in every probe.
    private enum lineSeparator = System.lineSeparator();

    private string render(string comments, bool escapeUnicode)
    {
        string text;
        if (comments !is null)
            text ~= commentsText(comments);
        text ~= "#" ~ new Date().toString() ~ lineSeparator;
        // Java 21 writes the stock entry set in the natural order of its keys.
        auto keys = keySet().toArray();
        stableSort(keys, (string a, string b) => utf16Compare(a, b));
        foreach (key; keys)
            text ~= saveConvert(key, true, escapeUnicode) ~ "=" ~ saveConvert(get(key), false,
                    escapeUnicode) ~ lineSeparator;
        return text;
    }

    /// Compare two strings by UTF-16 code unit, as Java's natural `String` order does.
    private static int utf16Compare(scope const(char)[] a, scope const(char)[] b)
    {
        const left = utf16Units(a);
        const right = utf16Units(b);
        const common = left.length < right.length ? left.length : right.length;
        foreach (i; 0 .. common)
        {
            if (left[i] != right[i])
                return left[i] < right[i] ? -1 : 1;
        }
        return left.length == right.length ? 0 : (left.length < right.length ? -1 : 1);
    }

    /// Java's `writeComments`: a leading `#`, non-Latin-1 units as `\uXXXX`, and a `#` on each continuation line
    /// unless it already starts with `#` or `!`.
    private static string commentsText(scope const(char)[] comments)
    {
        const units = utf16Units(comments);
        string text = "#";
        size_t current;
        size_t last;
        while (current < units.length)
        {
            const unit = units[current];
            if (unit > 0x00ff || unit == '\n' || unit == '\r')
            {
                if (last != current)
                    text ~= latin1Text(units[last .. current]);
                if (unit > 0x00ff)
                    text ~= "\\u" ~ hexUnit(unit);
                else
                {
                    text ~= lineSeparator;
                    if (unit == '\r' && current + 1 != units.length && units[current + 1] == '\n')
                        current++;
                    if (current + 1 == units.length || (units[current + 1] != '#' && units[current + 1] != '!'))
                        text ~= "#";
                }
                last = current + 1;
            }
            current++;
        }
        if (last != current)
            text ~= latin1Text(units[last .. current]);
        text ~= lineSeparator;
        return text;
    }

    /// Java's `saveConvert`: escape a key or value for the `.properties` format. `escapeUnicode` is false for the
    /// `Writer` form and true for the `OutputStream` form, as Java passes it.
    private static string saveConvert(scope const(char)[] text, bool escapeSpace, bool escapeUnicode)
    {
        const units = utf16Units(text);
        string result;
        size_t position;
        while (position < units.length)
        {
            const unit = units[position];
            if (unit > 61 && unit < 127)
            {
                if (unit == '\\')
                    result ~= "\\\\";
                else
                    result ~= cast(char) unit;
                position++;
                continue;
            }
            switch (unit)
            {
            case ' ':
                if (position == 0 || escapeSpace)
                    result ~= '\\';
                result ~= ' ';
                break;
            case '\t':
                result ~= "\\t";
                break;
            case '\n':
                result ~= "\\n";
                break;
            case '\r':
                result ~= "\\r";
                break;
            case '\f':
                result ~= "\\f";
                break;
            case '=':
            case ':':
            case '#':
            case '!':
                result ~= '\\';
                result ~= cast(char) unit;
                break;
            default:
                result ~= convertedUnit(unit, units, position, escapeUnicode);
            }
            position++;
        }
        return result;
    }

    /// The default arm of Java's `saveConvert`: a control or non-ASCII unit, escaped for the stream form and raw
    /// (as the code point's UTF-8) for the writer form.
    private static string convertedUnit(ushort unit, const(ushort)[] units, ref size_t position, bool escapeUnicode)
    {
        import flint.engine.aot.text : utf8;

        if (escapeUnicode && (unit < 0x20 || unit > 0x7e))
            return "\\u" ~ hexUnit(unit);
        if (unit <= 0x7e)
        {
            char[1] buffer = cast(char) unit;
            return buffer.idup;
        }
        // Java appends the raw UTF-16 units; D's string needs the code point's UTF-8 form.
        dchar codePoint = unit;
        if (unit >= 0xd800 && unit <= 0xdbff && position + 1 < units.length
                && units[position + 1] >= 0xdc00 && units[position + 1] <= 0xdfff)
        {
            codePoint = 0x10000 + ((unit - 0xd800) << 10) + (units[position + 1] - 0xdc00);
            position++;
        }
        const encoded = utf8(codePoint);
        return encoded is null ? "\uFFFD" : encoded;
    }

    /// The UTF-16 code units of `text`, as Java's `String.charAt` sees them.
    private static ushort[] utf16Units(scope const(char)[] text)
    {
        import flint.engine.aot.text : decodeUtf8;

        ushort[] units;
        size_t position;
        while (position < text.length)
        {
            const codePoint = decodeUtf8(text, position);
            if (codePoint <= 0xFFFF)
                units ~= cast(ushort) codePoint;
            else
            {
                const offset = codePoint - 0x10000;
                units ~= cast(ushort)(0xd800 + (offset >> 10));
                units ~= cast(ushort)(0xdc00 + (offset & 0x3ff));
            }
        }
        return units;
    }

    private static string hexUnit(ushort value)
    {
        static immutable char[] digits = "0123456789ABCDEF";
        char[4] buffer;
        buffer[0] = digits[(value >> 12) & 0xf];
        buffer[1] = digits[(value >> 8) & 0xf];
        buffer[2] = digits[(value >> 4) & 0xf];
        buffer[3] = digits[value & 0xf];
        return buffer.idup;
    }

    private static string latin1Text(scope const(ushort)[] units)
    {
        import flint.engine.aot.text : utf8;

        string text;
        foreach (unit; units)
            text ~= utf8(cast(dchar) unit);
        return text;
    }

    /// Load properties from `text` in the `.properties` format. Throws `IllegalArgumentException` on a malformed
    /// `\uXXXX` escape, with Java's message.
    void load(string text)
    {
        PropertyText input;
        input.text = text;
        char[] line;
        while (input.readLine(line))
            parseLine(line);
    }

    /// Load ISO-8859-1 properties from `stream`, leaving it open.
    void load(imported!"flint.java.io".InputStream stream)
    {
        if (stream is null)
            throw new NullPointerException();
        PropertyInput input;
        input.stream = stream;
        char[] line;
        while (input.readLine(line))
            parseLine(line);
    }

    private static bool isLineBreak(ubyte octet) pure nothrow @nogc
    {
        return octet == '\n' || octet == '\r';
    }

    private static struct PropertyInput
    {
        imported!"flint.java.io".InputStream stream;
        ubyte[8192] buffer;
        size_t position;
        size_t limit;
        bool ended;

        bool readLine(ref char[] line)
        {
            line.length = 0;
            bool escaped;
            skipLeading(false);
            while (available())
            {
                const octet = buffer[position++];
                if (line.length == 0 && (octet == '#' || octet == '!'))
                {
                    skipComment();
                    skipLeading(false);
                    continue;
                }
                if (isLineBreak(octet))
                {
                    if (line.length == 0)
                    {
                        skipLeading(false);
                        continue;
                    }
                    // Java refills at the end of the buffer before returning a terminated line.
                    if (!available() || !escaped)
                        break;
                    line.length--;
                    escaped = false;
                    skipContinuation(octet);
                    continue;
                }
                appendLatin1(line, octet);
                escaped = octet == '\\' && !escaped;
            }
            if (line.length == 0)
                return false;
            if (escaped)
                line.length--;
            return true;
        }

        static void appendLatin1(ref char[] line, ubyte octet)
        {
            if (octet < 0x80)
                line ~= cast(char) octet;
            else
            {
                line ~= cast(char)(0xc0 | (octet >> 6));
                line ~= cast(char)(0x80 | (octet & 0x3f));
            }
        }

        bool available()
        {
            if (position < limit)
                return true;
            if (ended)
                return false;
            const count = stream.read(buffer[]);
            ended = count <= 0;
            position = 0;
            limit = ended ? 0 : cast(size_t) count;
            return !ended;
        }

        void skipLeading(bool continuation)
        {
            while (available())
            {
                const octet = buffer[position];
                if (!isBlank(cast(char) octet) && (continuation || !isLineBreak(octet)))
                    return;
                position++;
            }
        }

        void skipComment()
        {
            while (available() && !isLineBreak(buffer[position]))
                position++;
        }

        void skipContinuation(ubyte terminator)
        {
            // The line-ending refill guarantees the next byte is buffered.
            if (terminator == '\r' && buffer[position] == '\n')
                position++;
            skipLeading(true);
        }
    }

    /// Java's `LineReader` over the in-memory UTF-8 `text`: paragraphs joined by trailing-backslash
    /// continuations, with leading blanks and line breaks skipped. A logical line that a trailing
    /// backslash leaves empty at the end of the input is still returned, so `parseLine` stores
    /// `("", "")`, as Java's reader returns a zero-length line there; blank lines that follow a
    /// continuation collapse to nothing.
    private struct PropertyText
    {
        const(char)[] text;
        size_t position;

        bool readLine(ref char[] line)
        {
            line.length = 0;
            bool escaped;
            skipLeading(false);
            while (position < text.length)
            {
                const octet = cast(ubyte) text[position++];
                if (line.length == 0 && (octet == '#' || octet == '!'))
                {
                    skipComment();
                    skipLeading(false);
                    continue;
                }
                if (isLineBreak(octet))
                {
                    if (line.length == 0)
                    {
                        skipLeading(false);
                        continue;
                    }
                    if (position >= text.length || !escaped)
                        break;
                    line.length--;
                    escaped = false;
                    skipContinuation(octet);
                    continue;
                }
                line ~= cast(char) octet;
                escaped = octet == '\\' && !escaped;
            }
            if (line.length == 0)
                return false;
            if (escaped)
                line.length--;
            return true;
        }

        void skipLeading(bool continuation)
        {
            while (position < text.length)
            {
                const octet = cast(ubyte) text[position];
                if (!isBlank(cast(char) octet) && (continuation || !isLineBreak(octet)))
                    return;
                position++;
            }
        }

        void skipComment()
        {
            while (position < text.length && !isLineBreak(cast(ubyte) text[position]))
                position++;
        }

        void skipContinuation(ubyte terminator)
        {
            if (terminator == '\r' && position < text.length && text[position] == '\n')
                position++;
            skipLeading(true);
        }
    }

    private void parseLine(scope const(char)[] line)
    {
        size_t keyEnd;
        bool escaped;
        for (; keyEnd < line.length; keyEnd++)
        {
            const c = line[keyEnd];
            if (escaped)
                escaped = false;
            else if (c == '\\')
                escaped = true;
            else if (c == '=' || c == ':' || isBlank(c))
                break;
        }
        size_t valueStart = skipBlanks(line, keyEnd);
        if (valueStart < line.length && (line[valueStart] == '=' || line[valueStart] == ':'))
            valueStart++;
        valueStart = skipBlanks(line, valueStart);
        put(unescape(line[0 .. keyEnd]), unescape(line[valueStart .. $]));
    }

    private static bool isBlank(char c) pure nothrow @nogc
    {
        return c == ' ' || c == '\t' || c == '\f';
    }

    private static size_t skipBlanks(scope const(char)[] text, size_t from) pure nothrow @nogc
    {
        while (from < text.length && isBlank(text[from]))
            from++;
        return from;
    }

    private static string unescape(scope const(char)[] text)
    {
        string result = "";
        for (size_t i = 0; i < text.length; i++)
        {
            if (text[i] != '\\' || i + 1 == text.length)
            {
                result ~= text[i];
                continue;
            }
            const c = text[++i];
            switch (c)
            {
            case 't':
                result ~= '\t';
                break;
            case 'n':
                result ~= '\n';
                break;
            case 'r':
                result ~= '\r';
                break;
            case 'f':
                result ~= '\f';
                break;
            case 'u':
                result ~= unicodeEscape(text, i);
                break;
            default:
                result ~= c;
            }
        }
        return result;
    }

    private static string unicodeEscape(scope const(char)[] text, ref size_t i)
    {
        import flint.engine.aot.text : utf8;

        auto value = escapeCodeUnit(text, i);
        if (value >= 0xd800 && value <= 0xdbff && text.length - i > 2 && text[i + 1 .. i + 3] == "\\u")
        {
            auto following = i + 2;
            const low = escapeCodeUnit(text, following);
            if (low >= 0xdc00 && low <= 0xdfff)
            {
                value = 0x10000 + ((value - 0xd800) << 10) + (low - 0xdc00);
                i = following;
            }
        }
        const encoded = utf8(value);
        return encoded is null ? "\uFFFD" : encoded; // A lone UTF-16 surrogate becomes U+FFFD under R14.
    }

    private static dchar escapeCodeUnit(scope const(char)[] text, ref size_t i)
    {
        if (text.length - i <= 4)
            throw new IllegalArgumentException("Malformed \\uxxxx encoding.");
        dchar value = 0;
        foreach (j; 1 .. 5)
        {
            const h = text[i + j];
            int digit;
            if (h >= '0' && h <= '9')
                digit = h - '0';
            else if (h >= 'a' && h <= 'f')
                digit = h - 'a' + 10;
            else if (h >= 'A' && h <= 'F')
                digit = h - 'A' + 10;
            else
                throw new IllegalArgumentException("Malformed \\uxxxx encoding.");
            value = value * 16 + digit;
        }
        i += 4;
        return value;
    }
}

