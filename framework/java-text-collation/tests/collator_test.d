// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Collator, RuleBasedCollator, CollationElementIterator and CollationKey against Temurin 21.0.13+9 (tests/golden,
/// tools/GenCollationData.java).
module flint.java.text.collator_test;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.collationkey : CollationKey;
import flint.java.text.collator : CollationElementIterator, Collator, RuleBasedCollator;
import flint.java.text.internal.utf16units : javaHashCode, toUtf16, toUtf8;
import flint.java.util.locale : Locale;

@safe:

@("Every corpus locale gets Temurin's rules, strength and decomposition, with and without the complete set") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    assert(checkLocales!"locales.tsv"() > 1100);
    registerLocaleTables(null);
    assert(checkLocales!"base/locales.tsv"() > 1100);
}

private size_t checkLocales(string golden)()
{
    import rules = flint.java.text.internal.collation.data.rules;

    size_t checked;
    foreach (line; lines(import(golden)))
    {
        const f = split(line, '\t');
        auto collator = cast(RuleBasedCollator) Collator.getInstance(corpusLocale(f[0]));
        const all = toUtf16(collator.getRules());
        assert(all[0 .. rules.defaultRules.length] == rules.defaultRules, f[0]);
        const tail = all[rules.defaultRules.length .. $];
        assert(tail.length == number(f[1]) && javaHashCode(tail) == number(f[2]), f[0]);
        assert(collator.getStrength() == number(f[3]) && collator.getDecomposition() == number(f[4]), f[0]);
        ++checked;
    }
    return checked;
}

@("Collation keys and comparisons of the string corpus match Temurin for 52 locales and every setting") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    const strings = corpusStrings();
    size_t configurations;
    foreach (line; lines(import("keys.tsv")))
    {
        const f = split(line, '\t');
        auto collator = Collator.getInstance(corpusLocale(f[0]));
        if (f[1] != "*")
        {
            collator.setStrength(number(f[1]));
            collator.setDecomposition(number(f[2]));
        }
        const name = f[0] ~ " " ~ f[1] ~ " " ~ f[2];
        const keys = split(f[3], ' ');
        assert(keys.length == strings.length);
        foreach (i, s; strings)
        {
            const units = keyUnits(collator.getCollationKey(s));
            const expected = split(keys[i], ':');
            assert(javaHashCode(units) == number(expected[0]) && units.length == number(expected[1]),
                    name ~ " key of #" ~ decimal(i));
        }
        const compares = split(f[4], ' ');
        const n = strings.length;
        foreach (i; 0 .. n)
        {
            const expected = numbers(compares[i], ',');
            assert(collator.compare(strings[i], strings[(i + 1) % n]) == expected[0],
                    name ~ " compare next #" ~ decimal(i));
            assert(collator.compare(strings[i], strings[(7 * i + 3) % n]) == expected[1],
                    name ~ " compare #" ~ decimal(i));
        }
        ++configurations;
    }
    assert(configurations == 52 + 6 * 8);
}

@("CollationElementIterator walks, offsets and expansions match Temurin") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    size_t checked;
    foreach (line; lines(import("iterator.tsv")))
    {
        const f = split(line, '\t');
        auto collator = cast(RuleBasedCollator) Collator.getInstance(corpusLocale(f[0]));
        collator.setDecomposition(number(f[1]));
        const s = codePoints(f[2]);
        const name = f[0] ~ " " ~ f[1] ~ " " ~ f[2];
        auto it = collator.getCollationElementIterator(s);
        const cap = 4 * cast(int) toUtf16(s).length + 8;
        string forward;
        int steps;
        for (int order; steps++ < cap && (order = it.next()) != CollationElementIterator.NULLORDER;)
            forward ~= (forward.length ? " " : "") ~ decimal(order) ~ "@" ~ decimal(
                    it.getOffset()) ~ "/" ~ decimal(it.getMaxExpansion(order));
        assert(forward == f[3], name ~ " forward: " ~ forward);
        string backward;
        steps = 0;
        for (int order; steps++ < cap && (order = it.previous()) != CollationElementIterator.NULLORDER;
                )
            backward ~= (backward.length ? " " : "") ~ decimal(order) ~ "@" ~ decimal(it.getOffset());
        assert(backward == f[4], name ~ " backward: " ~ backward);
        string offsets;
        foreach (k; 0 .. cast(int) toUtf16(s).length + 1)
        {
            it.setOffset(k);
            const offset = it.getOffset();
            offsets ~= (k ? " " : "") ~ decimal(offset) ~ "@" ~ decimal(it.next());
        }
        assert(offsets == f[5], name ~ " setOffset: " ~ offsets);
        ++checked;
    }
    assert(checked == 10 * 2 * 30);
}

@("RuleBasedCollator builds custom rules and rejects malformed ones as Temurin does") unittest
{
    import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
    import flint.java.text.simpledateformat : ParseException;

    const strings = corpusStrings();
    size_t built;
    size_t rejected;
    foreach (line; lines(import("rules.tsv")))
    {
        const f = split(line, '\t');
        const rules = codePoints(f[0]);
        switch (f[1])
        {
        case "ok":
            auto collator = new RuleBasedCollator(rules);
            assert(javaHashCode(toUtf16(collator.getRules())) == number(f[2]), f[0]);
            const keys = split(f[3], ' ');
            foreach (i, s; strings)
            {
                const units = keyUnits(collator.getCollationKey(s));
                const expected = split(keys[i], ':');
                assert(javaHashCode(units) == number(expected[0])
                        && units.length == number(expected[1]), f[0] ~ " key of #" ~ decimal(i));
            }
            ++built;
            break;
        case "error":
            try
            {
                new RuleBasedCollator(rules);
                assert(false, f[0]);
            }
            catch (ParseException e)
                assert(e.getMessage() == codePoints(f[2]) && e.getErrorOffset() == number(f[3]),
                        f[0] ~ ": " ~ e.getMessage());
            ++rejected;
            break;
        case "ArrayIndexOutOfBoundsException":
            try
            {
                new RuleBasedCollator(rules);
                assert(false, f[0]);
            }
            catch (ArrayIndexOutOfBoundsException e)
                assert(e.msg == codePoints(f[2]), f[0] ~ ": " ~ e.msg);
            ++rejected;
            break;
        default:
            assert(f[1] == "StringIndexOutOfBoundsException", f[1]);
            try
            {
                new RuleBasedCollator(rules);
                assert(false, f[0]);
            }
            catch (IndexOutOfBoundsException e)
                assert(e.msg == codePoints(f[2]), f[0] ~ ": " ~ e.msg);
            ++rejected;
            break;
        }
    }
    assert(built > 20 && rejected > 10);
}

@("NFD and the builder's rule normalization match Temurin's ICU") unittest
{
    import flint.java.text.internal.collation.normalizer : canonicalDecomposeWithSingleQuotation, nfd;

    size_t checked;
    foreach (line; lines(import("normalize.tsv")))
    {
        const f = split(line, '\t');
        if (f[0] == "nfd")
        {
            assert(nfd(toUtf16(codePoints(f[1]))) == toUtf16(codePoints(f[2])), f[1]);
            ++checked;
            continue;
        }
        if (f[1][0] == '#')
            continue; // a tailored locale's rules: checked through the rules of every corpus locale below
        const quoted = canonicalDecomposeWithSingleQuotation(toUtf16(codePoints(f[1])));
        assert(!quoted.overrun && quoted.text.length == number(f[2]), f[1]);
        assert(javaHashCode(quoted.text) == number(f[3]), f[1]);
        ++checked;
    }
    assert(checked > 500);
}

@("The tailorings' rule normalization matches Temurin's") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.text.internal.collation.normalizer : canonicalDecomposeWithSingleQuotation;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    int[string] expected;
    foreach (line; lines(import("normalize.tsv")))
    {
        const f = split(line, '\t');
        if (f[0] == "quoted" && f[1][0] == '#')
            expected[f[1]] = number(f[3]);
    }
    size_t checked;
    foreach (tag; ["", "ja", "ko", "zh", "zh-TW", "ar", "th", "vi", "hi", "sv"])
    {
        const rules = toUtf16((cast(RuleBasedCollator) Collator.getInstance(corpusLocale(tag))).getRules());
        const key = "#" ~ decimal(rules.length) ~ ":" ~ decimal(javaHashCode(rules));
        if (key !in expected)
            continue;
        const quoted = canonicalDecomposeWithSingleQuotation(rules);
        assert(javaHashCode(quoted.text) == expected[key], tag);
        ++checked;
    }
    assert(checked >= 9);
}

@("Collator API: strength and decomposition, equality, copies, keys and sorting") unittest
{
    auto collator = Collator.getInstance(Locale.US);
    assert(collator.getStrength() == Collator.TERTIARY);
    assert(collator.getDecomposition() == Collator.NO_DECOMPOSITION);
    assert(collator.compare("abc", "ABC") < 0 && collator.compare("b", "a") > 0 && collator.equals("a", "a"));
    collator.setStrength(Collator.PRIMARY);
    assert(collator.equals("abc", "ABC") && collator.equals("\u00E0", "a"));
    foreach (bad; [-1, 4])
    {
        bool threw;
        try
            collator.setStrength(bad);
        catch (IllegalArgumentException e)
            threw = e.msg == "Incorrect comparison level.";
        assert(threw);
    }
    bool threw;
    try
        collator.setDecomposition(7);
    catch (IllegalArgumentException e)
        threw = e.msg == "Wrong decomposition mode.";
    assert(threw);
    threw = false;
    try
        collator.setDecomposition(Collator.FULL_DECOMPOSITION);
    catch (UnsupportedOperationException)
        threw = true;
    assert(threw && collator.getDecomposition() == Collator.NO_DECOMPOSITION);
    collator.setDecomposition(Collator.CANONICAL_DECOMPOSITION);
    assert(collator.getDecomposition() == Collator.CANONICAL_DECOMPOSITION);

    auto copy = collator.clone();
    assert(copy !is collator && copy == collator && copy.hashCode() == collator.hashCode());
    copy.setStrength(Collator.TERTIARY);
    assert(copy != collator && collator.getStrength() == Collator.PRIMARY);
    auto root = Collator.getInstance(Locale.ROOT);
    assert(root == Collator.getInstance(Locale.ENGLISH));
    auto custom = new RuleBasedCollator("< a < b");
    assert(custom != root && custom.getRules() == "< a < b");

    auto en = Collator.getInstance(Locale.ENGLISH);
    auto apple = en.getCollationKey("apple");
    auto banana = en.getCollationKey("Banana");
    assert(apple.compareTo(banana) == -1 && banana.compareTo(apple) == 1);
    assert(apple.compareTo(en.getCollationKey("apple")) == 0 && apple == en.getCollationKey("apple"));
    assert(apple.getSourceString() == "apple" && apple.toByteArray().length % 2 == 0);
    assert(apple.hashCode() == en.getCollationKey("apple").hashCode());

    import std.algorithm.sorting : sort;

    auto words = [
        "peach", "P\u00E9ch\u00E9", "p\u00E9ch\u00E9", "Peach", "apple", "\u00C4pfel", "zebra"
    ];
    sort!((a, b) => en.compare(a, b) < 0)(words);
    // Temurin: \u00C4pfel|apple|peach|Peach|p\u00E9ch\u00E9|P\u00E9ch\u00E9|zebra
    assert(words == [
        "\u00C4pfel", "apple", "peach", "Peach", "p\u00E9ch\u00E9", "P\u00E9ch\u00E9", "zebra"
    ]);
}

@("A null String is the empty one (R26), and getAvailableLocales is not declared (deferred)") unittest
{
    auto collator = Collator.getInstance(Locale.ROOT);
    assert(collator.compare(null, "") == 0 && collator.compare(null, "a") < 0 && collator.equals(null, ""));
    auto key = collator.getCollationKey(null);
    assert(key.getSourceString() == "" && key.compareTo(collator.getCollationKey("")) == 0);
    static assert(!__traits(compiles, Collator.getAvailableLocales()));
}

@("A tailored locale collates with the root rules until the complete locale set is registered") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    const swedish = Locale.forLanguageTag("sv");
    assert(Collator.getInstance(swedish).compare("\u00E4", "z") < 0);
    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    assert(Collator.getInstance(swedish).compare("\u00E4", "z") > 0);
    assert(Collator.getInstance(Locale.forLanguageTag("en-u-ks-level1")).equals("A", "a"));
}

// ---------------------------------------------------------------------------------------------------------------
// Golden helpers

private const(wchar)[] keyUnits(CollationKey key)
{
    const bytes = key.toByteArray();
    auto units = new wchar[bytes.length / 2];
    foreach (i, ref unit; units)
        unit = cast(wchar)((bytes[2 * i] & 0xFF) << 8 | (bytes[2 * i + 1] & 0xFF));
    return units;
}

private string[] corpusStrings()
{
    string[] result;
    foreach (line; lines(import("strings.txt")))
        result ~= codePoints(line);
    return result;
}

// Dot-separated hex code points ('-' is empty) as a D string.
private string codePoints(string text)
{
    if (text == "-")
        return "";
    wchar[] units;
    foreach (part; split(text, '.'))
    {
        const cp = hex(part);
        if (cp >= 0x10000)
        {
            units ~= cast(wchar)(0xD800 + ((cp - 0x10000) >> 10));
            units ~= cast(wchar)(0xDC00 + ((cp - 0x10000) & 0x3FF));
        }
        else
            units ~= cast(wchar) cp;
    }
    return toUtf8(units);
}

private Locale corpusLocale(string tag)
{
    if (tag.length && tag[0] == '@')
    {
        string[3] parts;
        size_t part;
        foreach (c; tag[1 .. $])
            if (c == '_' && part < 2)
                ++part;
            else
                parts[part] ~= c;
        return Locale.of(parts[0], parts[1], parts[2]);
    }
    return Locale.forLanguageTag(tag.length ? tag : "und");
}

private string[] lines(string text) pure
{
    string[] result;
    foreach (line; split(text, '\n'))
        if (line.length && line[0] != '#')
            result ~= line;
    return result;
}

private string[] split(string text, char separator) pure
{
    string[] result;
    size_t from;
    foreach (i, c; text)
        if (c == separator)
        {
            result ~= text[from .. i];
            from = i + 1;
        }
    result ~= text[from .. $];
    return result;
}

private int number(string text) pure
{
    int sign = 1;
    if (text.length && text[0] == '-')
    {
        sign = -1;
        text = text[1 .. $];
    }
    int value;
    foreach (c; text)
        value = value * 10 + (c - '0');
    return sign * value;
}

private int[] numbers(string text, char separator = ' ') pure
{
    int[] result;
    if (text.length)
        foreach (part; split(text, separator))
            result ~= number(part);
    return result;
}

private uint hex(string text) pure
{
    uint value;
    foreach (c; text)
        value = value * 16 + (c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10);
    return value;
}

private string decimal(long value) pure
{
    if (value < 0)
        return "-" ~ decimal(-value);
    char[20] digits;
    size_t start = digits.length;
    do
    {
        digits[--start] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value);
    return digits[start .. $].idup;
}
