// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The `DateFormat` style patterns (`flint.java.util.internal.locale.patterns`) against Temurin 21.0.13+9's
`DateFormat.getDateInstance`, `getTimeInstance` and `getDateTimeInstance` patterns: tests/golden/dates.tsv with the
complete set registered and tests/golden/base/dates.tsv without it (Temurin with --limit-modules java.base), for
every root and English corpus locale, every style pair, and the Buddhist and Japanese calendars.
+/
module flint.java.util.internal.locale.date_patterns_test;

import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.internal.locale.golden_support : array, inBothSets, javaLocale, rows, withAllLocales;
import flint.java.util.internal.locale.patterns : dateTimePattern;
import flint.java.util.locale : Locale;

@safe:

private void checkPatterns(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "dates.tsv")))
    {
        const locale = javaLocale(row[0]);
        string[] dates;
        string[] times;
        foreach (style; 0 .. 4)
        {
            dates ~= dateTimePattern(-1, style, locale);
            times ~= dateTimePattern(style, -1, locale);
        }
        assert(dates == array(row[8]), row[0]);
        assert(times == array(row[9]), row[0]);
        assert([dateTimePattern(0, 0, locale), dateTimePattern(3, 3, locale)] == array(row[10]), row[0]);
        string[] styles;
        foreach (i; 0 .. 16)
            styles ~= dateTimePattern(i % 4, i / 4, locale);
        assert(styles == array(row[11]), row[0]);
        ++checked;
    }
    assert(checked > 120);
}

@("The DateFormat style patterns are Temurin's, with the Buddhist and Japanese calendars, in both sets") unittest
{
    inBothSets!checkPatterns();
}

@("A locale Flint does not keep throws once the complete set is registered; no style is an error") unittest
{
    const germany = Locale.of("de", "DE");
    assert(dateTimePattern(-1, 3, germany) == "y-MM-dd");
    withAllLocales(() {
        bool threw;
        try
            dateTimePattern(-1, 3, germany);
        catch (UnsupportedOperationException e)
            threw = true;
        assert(threw);
    });
    bool threw;
    try
        dateTimePattern(-1, -1, Locale.US);
    catch (IllegalArgumentException e)
    {
        assert(e.msg == "No date or time style specified");
        threw = true;
    }
    assert(threw);
}
