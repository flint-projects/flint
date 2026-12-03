// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Reads the Temurin 21.0.13+9 goldens GenLocaleData.java writes (tests/golden/*.tsv).
module flint.java.util.internal.locale.golden_support;

import flint.java.util.internal.locale.provider : LocaleId, registerLocaleTables;
import flint.java.util.locale : Locale;

@safe:

/// The tab-separated fields of each non-comment line.
string[][] rows(string text) pure
{
    string[][] result;
    size_t start;
    while (start < text.length)
    {
        size_t end = start;
        while (end < text.length && text[end] != '\n')
            ++end;
        const line = text[start .. end];
        start = end + 1;
        if (!line.length || line[0] == '#')
            continue;
        string[] fields;
        size_t from;
        foreach (i, c; line)
            if (c == '\t')
            {
                fields ~= line[from .. i];
                from = i + 1;
            }
        fields ~= line[from .. $];
        result ~= fields;
    }
    return result;
}

/// A golden string: `\N` is null; `\\`, `\t`, `\n` and (inside arrays) `\p` are escapes.
string field(string text) pure
{
    if (text == `\N`)
        return null;
    string result;
    for (size_t i; i < text.length; ++i)
    {
        if (text[i] != '\\' || i + 1 == text.length)
        {
            result ~= text[i];
            continue;
        }
        const c = text[++i];
        result ~= c == 't' ? '\t' : c == 'n' ? '\n' : c == 'p' ? '|' : c;
    }
    return result.length ? result : "";
}

/// A golden string array, `|`-separated, or null for `\N`.
string[] array(string text) pure
{
    if (text == `\N`)
        return null;
    string[] result;
    size_t from;
    foreach (i, c; text)
        if (c == '|')
        {
            result ~= field(text[from .. i]);
            from = i + 1;
        }
    result ~= field(text[from .. $]);
    return result;
}

/// One corpus locale: the Java Locale's parts and its nu and rg types, from chains.tsv.
struct CorpusLocale
{
    string tag; ///
    LocaleId id; ///
    string nu; ///
    string rg; ///
}

/// The corpus locale of `tag`.
CorpusLocale corpusLocaleOf(string tag) pure
{
    foreach (locale; corpus())
        if (locale.tag == tag)
            return locale;
    assert(false, tag);
}

/// Whether Java formats dates of `tag` with a calendar other than the Gregorian one, whose patterns are the
/// `<calendar>.DatePatterns` keys (dateformatsymbols_test checks them through the patterns module).
bool otherCalendar(string tag) pure nothrow @nogc
{
    foreach (i; 0 .. tag.length)
        if (tag[i .. $].length >= 5 && tag[i .. i + 5] == "-u-ca")
            return true;
    // Java's Calendar.getInstance gives Thai Thailand the Buddhist calendar.
    return tag == "@ja_JP_JP" || tag == "@th_TH_TH" || (tag.length >= 5 && tag[0 .. 5] == "th-TH");
}

/// The Java `Locale` of a corpus tag: a language tag, or `@language_COUNTRY_variant` for `Locale.of`.
Locale javaLocale(string tag)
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

/// The corpus, keyed by tag, in golden order.
CorpusLocale[] corpus() pure
{
    CorpusLocale[] result;
    foreach (row; rows(import("chains.tsv")))
        result ~= CorpusLocale(row[0], LocaleId(row[1], row[2], row[3], field(row[4]), row[5] == "1"),
                field(row[6]), field(row[7]));
    return result;
}

/// Runs `check!set` for the complete data set (registered, goldens in tests/golden) and then for the java.base set
/// (unregistered, goldens in tests/golden/base).
void inBothSets(alias check)()
{
    import flint.java.locale.all : registerAllLocales;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    check!""();
    registerLocaleTables(null);
    check!"base/"();
}

/// Runs `check` with the complete data set registered.
void withAllLocales(scope void delegate() @safe check)
{
    import flint.java.locale.all : registerAllLocales;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    check();
}

/// The UTF-16 length and Java `String.hashCode` of a UTF-8 string, as the collation goldens record rules.
int[2] javaLengthAndHash(scope const(char)[] text) pure nothrow @nogc
{
    int length;
    int hash;
    void unit(uint u)
    {
        ++length;
        hash = 31 * hash + cast(int) u;
    }

    for (size_t i; i < text.length;)
    {
        const lead = cast(ubyte) text[i];
        uint cp;
        size_t n;
        if (lead < 0x80)
        {
            cp = lead;
            n = 1;
        }
        else if (lead < 0xE0)
        {
            cp = lead & 0x1F;
            n = 2;
        }
        else if (lead < 0xF0)
        {
            cp = lead & 0x0F;
            n = 3;
        }
        else
        {
            cp = lead & 0x07;
            n = 4;
        }
        foreach (j; 1 .. n)
            cp = cp << 6 | (text[i + j] & 0x3F);
        i += n;
        if (cp < 0x10000)
            unit(cp);
        else
        {
            unit(0xD800 + ((cp - 0x10000) >> 10));
            unit(0xDC00 + ((cp - 0x10000) & 0x3FF));
        }
    }
    return [length, hash];
}
