// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The `DateFormat` style patterns (`flint.java.util.internal.locale.patterns`) against Temurin 21.0.13+9's
`DateFormat.getDateInstance`, `getTimeInstance` and `getDateTimeInstance` patterns: tests/golden/dates.tsv with the
complete set registered and tests/golden/base/dates.tsv without it (Temurin with --limit-modules java.base), for
every root and English corpus locale, every style pair, and the Buddhist and Japanese calendars.
+/
module flint.java.util.internal.locale.date_patterns_test;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.internal.locale.golden_support : array, inBothSets, javaLocale, rows, withAllLocales;
import flint.java.util.internal.locale.patterns : DateNames, dateNames, dateTimePattern,
    dateTimePatternIn, resourceDateTimePattern;
import flint.java.util.internal.locale.provider : LocaleId, dateBundle, formatDateBundle;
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

private void checkNames(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "dates.tsv")))
    {
        const names = dateNames(javaLocale(row[0]));
        assert(names.kept, row[0]);
        assert(names.eras == array(row[1]), row[0]);
        assert(names.months == array(row[2])[0 .. names.months.length], row[0]);
        assert(names.shortMonths == array(row[3])[0 .. names.shortMonths.length], row[0]);
        assert([""] ~ names.weekdays == array(row[4]), row[0]);
        assert([""] ~ names.shortWeekdays == array(row[5]), row[0]);
        assert(names.ampms == array(row[6]), row[0]);
        ++checked;
    }
    assert(checked > 120);
}

@("dateNames gives DateFormatSymbols' names, from constants for root and English, in both sets") unittest
{
    inBothSets!checkNames();
    withAllLocales(() { assert(!dateNames(Locale.of("de", "DE")).kept); });
}

private void checkConstants(string set)()
{
    // The root and English constants are what the tables hold.
    foreach (locale; [Locale.ROOT, Locale.ENGLISH, Locale.US])
    {
        const id = LocaleId.of(locale);
        foreach (time; -1 .. 4)
            foreach (date; -1 .. 4)
            {
                if (time < 0 && date < 0)
                    continue;
                assert(dateTimePattern(time, date,
                        locale) == dateTimePatternIn(formatDateBundle(id), time, date, "gregory"));
                assert(resourceDateTimePattern(time, date,
                        locale) == dateTimePatternIn(dateBundle(id), time, date, "gregory"));
            }
    }
}

@("The root and English pattern constants match the tables in both sets") unittest
{
    inBothSets!checkConstants();
}
