// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`NumberFormat` and the `DateFormat` factories over the locale provider engine, against Temurin 21.0.13+9:
tests/golden/numberformat.tsv and dateformat.tsv (written by tools/GenLocaleFormats.java on the full runtime) with
flint:java-locale's complete set registered, and tests/golden/base/ (Temurin with --limit-modules java.base)
without it (D-JDK-12). Numbers cover every corpus locale; dates the root and English date locales.
+/
module flint.java.text.locale_formats_test;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text : DateFormat, NumberFormat, SimpleDateFormat;
import flint.java.util.date : Date;
import flint.java.util.locale : Locale;

@safe:

private immutable double[14] doubles = [
    1_234_567.891, -1_234.5, 0.5, 1.0005, -0.0001, 2.5, 3.5, 1e20, 123_456_789_012.3456, 1.0E-7,
    double.nan, double.infinity, -double.infinity, -0.0
];
private immutable long[4] longs = [0, -9_876_543_210L, long.min, 1234];
private immutable double[5] integers = [1_234_567.891, -1_234.5, 2.5, 3.5, -0.0001];
// 2024-03-05T14:07:09.123Z and 2001-07-04T03:15:06Z.
private immutable long[2] instants = [1_709_647_629_123L, 994_216_506_000L];
private immutable int[2][6] dateTimeStyles = [[0, 0], [1, 1], [2, 2], [3, 3], [0, 3], [3, 0]];

// Runs `check!set` with the complete set registered (goldens in tests/golden) and without it (tests/golden/base).
private void inBothSets(alias check)()
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    check!""();
    registerLocaleTables(null);
    check!"base/"();
}

private void checkNumbers(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "numberformat.tsv")))
    {
        const locale = javaLocale(row[0]);
        if (row[1] == `\N`)
        {
            // Digits outside the BMP, which Java writes as lone surrogates.
            bool threw;
            try
                NumberFormat.getInstance(locale);
            catch (UnsupportedOperationException)
                threw = true;
            assert(threw, row[0]);
            continue;
        }
        const number = NumberFormat.getInstance(locale);
        const integer = NumberFormat.getIntegerInstance(locale);
        string[] got;
        foreach (value; doubles)
            got ~= number.format(value);
        assert(got == array(row[1]), row[0] ~ ": " ~ join(got));
        got = null;
        foreach (value; longs)
            got ~= number.format(value);
        assert(got == array(row[2]), row[0] ~ ": " ~ join(got));
        got = null;
        foreach (value; integers)
            got ~= integer.format(value);
        assert(got == array(row[3]), row[0] ~ ": " ~ join(got));
        ++checked;
    }
    assert(checked > 1000);
}

@("NumberFormat.getInstance and getIntegerInstance format as Temurin for every corpus locale, in both sets") unittest
{
    inBothSets!checkNumbers();
}

// Whether Java formats dates of the locale (after its rg override) with a calendar other than the Gregorian one,
// which Flint refuses.
private bool otherCalendar(const Locale locale)
{
    import flint.java.util.internal.locale.patterns : calendarType;
    import flint.java.util.internal.locale.provider : LocaleId, regionOverride;

    const rg = locale.getUnicodeLocaleType("rg");
    char[2] buffer;
    const region = rg.isNull ? null : regionOverride(rg.get, buffer);
    scope id = LocaleId.of(locale);
    if (region !is null)
        id.region = region;
    const ca = locale.getUnicodeLocaleType("ca");
    return calendarType(ca.isNull ? null : ca.get, id) != "gregory";
}

private void checkDates(string set)()
{
    size_t checked;
    size_t refused;
    foreach (row; rows(import(set ~ "dateformat.tsv")))
    {
        const locale = javaLocale(row[0]);
        if (otherCalendar(locale))
        {
            bool threw;
            try
                DateFormat.getDateInstance(DateFormat.FULL, locale);
            catch (UnsupportedOperationException)
                threw = true;
            assert(threw, row[0]);
            ++refused;
            continue;
        }
        size_t column = 1;
        foreach (instant; instants)
        {
            auto date = new Date(instant);
            string[] dates;
            string[] times;
            foreach (style; 0 .. 4)
            {
                dates ~= DateFormat.getDateInstance(style, locale).format(date);
                times ~= DateFormat.getTimeInstance(style, locale).format(date);
            }
            assert(dates == array(row[column++]), row[0] ~ ": " ~ join(dates));
            assert(times == array(row[column++]), row[0] ~ ": " ~ join(times));
            if (instant != instants[0])
                continue;
            string[] dateTimes;
            foreach (styles; dateTimeStyles)
                dateTimes ~= DateFormat.getDateTimeInstance(styles[0], styles[1], locale).format(date);
            assert(dateTimes == array(row[column++]), row[0] ~ ": " ~ join(dateTimes));
        }
        ++checked;
    }
    assert(checked > 120 && refused >= (set.length ? 3 : 0));
}

@("The DateFormat factories format as Temurin for every root and English date locale, in both sets") unittest
{
    inBothSets!checkDates();
}

@("The factories check their styles, and a locale whose names are not kept is refused") unittest
{
    foreach (style; [-1, 4])
    {
        bool threw;
        try
            DateFormat.getTimeInstance(style, Locale.US);
        catch (IllegalArgumentException e)
        {
            assert(e.msg == "Illegal time style " ~ (style < 0 ? "-1" : "4"));
            threw = true;
        }
        assert(threw);
        threw = false;
        try
            DateFormat.getDateInstance(style, Locale.US);
        catch (IllegalArgumentException e)
        {
            assert(e.msg == "Illegal date style " ~ (style < 0 ? "-1" : "4"));
            threw = true;
        }
        assert(threw);
    }
    // Without registered data Java (java.base alone) formats a French date with root's names and patterns.
    const french = Locale.FRANCE;
    assert(DateFormat.getDateInstance(DateFormat.LONG, french).format(new Date(instants[0])) == "2024 Mar 5");
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    bool threw;
    try
        DateFormat.getDateInstance(DateFormat.LONG, french);
    catch (UnsupportedOperationException)
        threw = true;
    assert(threw);
    threw = false;
    try
        new SimpleDateFormat("MMMM", french);
    catch (IllegalArgumentException e)
        threw = true;
    assert(threw);
    // A numeric pattern needs no names.
    assert(new SimpleDateFormat("yyyy", french).format(new Date(instants[0])) == "2024");
}

@("new SimpleDateFormat() and DateFormat.getInstance() use the default locale's SHORT patterns") unittest
{
    import flint.java.util.internal.locale.patterns : resourceDateTimePattern;

    const locale = Locale.getDefault();
    assert(new SimpleDateFormat().toPattern() == resourceDateTimePattern(3, 3, locale));
    assert((cast(SimpleDateFormat) DateFormat.getInstance())
            .toPattern() == (cast(SimpleDateFormat) DateFormat.getDateTimeInstance(3, 3, locale)).toPattern());
    assert(resourceDateTimePattern(3, 3, Locale.US) == "M/d/yy, h:mm a");
    assert((cast(SimpleDateFormat) DateFormat.getTimeInstance(DateFormat.DEFAULT, Locale.US))
            .toPattern() == "h:mm:ss a");
}

@("MessageFormat formats numbers with the locale's NumberFormat") unittest
{
    import flint.engine.aot.any : Any;
    import flint.java.text : MessageFormat;

    auto french = new MessageFormat("{0} {1,number,integer}", Locale.FRANCE);
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    assert(french.format([Any.of(1234.5), Any.of(-9876)]) == "1,234.5 -9,876");
    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    assert(french.format([Any.of(1234.5), Any.of(-9876)]) == "1 234,5 -9 876");
}

// ---- the goldens' format (flint:java-locale's tests/golden_support)

private string[][] rows(string text)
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

private string field(string text)
{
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

private string[] array(string text)
{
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

private string join(const string[] items)
{
    string result;
    foreach (i, item; items)
        result ~= (i ? "|" : "") ~ item;
    return result;
}

// The Java Locale of a corpus tag: a language tag, or "@language_COUNTRY_variant" for Locale.of.
private Locale javaLocale(string tag)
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
