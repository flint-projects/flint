// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.text.DateFormatSymbols` against Temurin 21.0.13+9: tests/golden/dates.tsv with the complete set registered
and tests/golden/base/dates.tsv without it (Temurin with --limit-modules java.base), for every root and English
corpus locale, and the setters, zone strings, equality and hash values (from the same Temurin).
+/
module flint.java.util.internal.locale.dateformatsymbols_test;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.dateformatsymbols : DateFormatSymbols;
import flint.java.util.internal.locale.golden_support : array, inBothSets, javaLocale, rows, withAllLocales;
import flint.java.util.locale : Locale;

@safe:

private void checkSymbols(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "dates.tsv")))
    {
        const locale = javaLocale(row[0]);
        auto symbols = DateFormatSymbols.getInstance(locale);
        assert(symbols.getEras() == array(row[1]), row[0]);
        assert(symbols.getMonths() == array(row[2]), row[0]);
        assert(symbols.getShortMonths() == array(row[3]), row[0]);
        assert(symbols.getWeekdays() == array(row[4]), row[0]);
        assert(symbols.getShortWeekdays() == array(row[5]), row[0]);
        assert(symbols.getAmPmStrings() == array(row[6]), row[0]);
        assert(symbols.getLocalPatternChars() == row[7], row[0]);
        assert(symbols.equals(new DateFormatSymbols(locale)), row[0]);
        ++checked;
    }
    assert(checked > 120);
}

@("DateFormatSymbols.getInstance gives Temurin's arrays for every root and English locale, in both sets") unittest
{
    inBothSets!checkSymbols();
}

@("Without registration a non-English locale answers from root; with it, one Flint does not keep throws") unittest
{
    const germany = Locale.of("de", "DE");
    assert(DateFormatSymbols.getInstance(germany).getMonths()[0] == "Jan");
    withAllLocales(() {
        bool threw;
        try
            DateFormatSymbols.getInstance(germany);
        catch (UnsupportedOperationException e)
            threw = true;
        assert(threw);
    });
}

@("Getters and setters copy their arrays, as Java's do") unittest
{
    auto symbols = new DateFormatSymbols(Locale.US);
    auto months = symbols.getMonths();
    months[0] = "Changed";
    assert(symbols.getMonths()[0] == "January");
    auto eras = ["B", "A"];
    symbols.setEras(eras);
    eras[0] = "Changed";
    assert(symbols.getEras() == ["B", "A"]);
    symbols.setMonths(["m"]);
    symbols.setShortMonths(["s"]);
    symbols.setWeekdays(["", "w"]);
    symbols.setShortWeekdays(["", "sw"]);
    symbols.setAmPmStrings(["a", "p"]);
    symbols.setLocalPatternChars("abc");
    assert(symbols.getMonths() == ["m"] && symbols.getShortMonths() == ["s"]);
    assert(symbols.getWeekdays() == ["", "w"] && symbols.getShortWeekdays() == ["", "sw"]);
    assert(symbols.getAmPmStrings() == ["a", "p"] && symbols.getLocalPatternChars() == "abc");
}

@("Zone strings: set ones are copied and checked; the locale's own are not kept (D-JDK-14)") unittest
{
    auto symbols = DateFormatSymbols.getInstance(Locale.US);
    bool threw;
    try
        symbols.getZoneStrings();
    catch (UnsupportedOperationException e)
        threw = true;
    assert(threw);
    threw = false;
    try
        symbols.setZoneStrings([["a", "b", "c", "d"]]);
    catch (IllegalArgumentException e)
    {
        assert(e.msg == "Row 0 of the input array does not have a length of at least 5");
        threw = true;
    }
    assert(threw);
    auto zones = [["UTC", "Coordinated Universal Time", "UTC", "Coordinated Universal Time", "UTC"]];
    symbols.setZoneStrings(zones);
    zones[0][0] = "Changed";
    auto copy = symbols.getZoneStrings();
    assert(copy[0][0] == "UTC");
    copy[0][0] = "Changed";
    assert(symbols.getZoneStrings()[0][0] == "UTC");
}

@("equals, hashCode and clone follow Java (values from Temurin with zone strings set)") unittest
{
    static immutable string[][] zones = [
        ["UTC", "Coordinated Universal Time", "UTC", "Coordinated Universal Time", "UTC"],
        ["X", "a", "b", "c", "d", "e"]
    ];
    static void check(Locale locale, int first, int second)
    {
        auto symbols = DateFormatSymbols.getInstance(locale);
        symbols.setZoneStrings([zones[0].dup, zones[1].dup]);
        assert(symbols.hashCode() == first);
        symbols.setLocalPatternChars("abc");
        symbols.setAmPmStrings(["x", "y", "z"]);
        assert(symbols.hashCode() == second);
    }

    check(Locale.US, -912_999_116, 1_182_973_352);
    check(Locale.ROOT, -454_844_222, 1_641_128_246);
    withAllLocales(() => check(Locale.UK, 30_661_020, 2_122_668_560));
    check(Locale.UK, -912_999_116, 1_182_973_352);

    auto us = DateFormatSymbols.getInstance(Locale.US);
    assert(us.equals(DateFormatSymbols.getInstance(Locale.ENGLISH)));
    assert(!us.equals(DateFormatSymbols.getInstance(Locale.ROOT)));
    assert(us.equals(DateFormatSymbols.getInstance(Locale.UK)));
    withAllLocales(() {
        assert(!DateFormatSymbols.getInstance(Locale.US).equals(DateFormatSymbols.getInstance(Locale.UK)));
    });
    auto copy = us.clone().get!DateFormatSymbols;
    assert(copy !is us && copy.equals(us) && copy.hashCode() == us.hashCode());
    copy.setMonths(["x"]);
    assert(!copy.equals(us) && us.getMonths()[0] == "January");
    assert(us == DateFormatSymbols.getInstance(Locale.US));
}
