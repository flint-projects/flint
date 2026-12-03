// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The engine's date bundles and locale names against Temurin 21.0.13+9 (tests/golden/dates.tsv and names.tsv), read
the way `DateFormatSymbols.initializeData`, `LocaleResources.getDateTimePattern` and `Locale.getDisplayLanguage`,
`getDisplayScript`, `getDisplayCountry` and `getDisplayVariant` read them, for every root and English locale of the
corpus.
+/
module flint.java.util.internal.locale.dates_names_test;

import flint.java.util.internal.locale.golden_support : CorpusLocale, array, corpus, inBothSets,
    otherCalendar, rows, withAllLocales;
import flint.java.util.internal.locale.provider;

@safe:

private CorpusLocale find(string tag)
{
    foreach (locale; corpus())
        if (locale.tag == tag)
            return locale;
    assert(false, tag);
}

private string[] strings(LocaleStrings value)
{
    assert(value.found);
    string[] result;
    foreach (i; 0 .. value.length)
        result ~= value[i];
    return result;
}

private string style(BundleRef bundle, string key, size_t index)
{
    const styles = strings(bundle.get(key));
    return styles.length > 1 ? styles[index] : styles[0];
}

private string substitute(string pattern, string time, string date)
{
    string result;
    for (size_t i; i < pattern.length; ++i)
    {
        if (i + 2 < pattern.length && pattern[i] == '{' && pattern[i + 2] == '}')
        {
            result ~= pattern[i + 1] == '0' ? time : date;
            i += 2;
            continue;
        }
        result ~= pattern[i];
    }
    return result;
}

/// Checks the date bundle the format services read for the locale of a dates.tsv row; false for a row of another
/// calendar, which the tables do not keep.
bool checkDateRow(const string[] row, const CorpusLocale locale)
{
    if (otherCalendar(row[0]))
        return false;
    // DateFormatSymbols and DateFormat read the bundle of the locale's region override.
    char[2] buffer;
    const region = locale.rg is null ? null : regionOverride(locale.rg, buffer);
    LocaleId id = locale.id;
    if (region !is null)
        id.region = region;
    const bundle = formatDateBundle(id);
    assert(bundle.status == LookupStatus.found, locale.tag);
    const eras = bundle.containsKey("Eras") ? bundle.get("Eras") : bundle.containsKey("long.Eras")
        ? bundle.get("long.Eras") : bundle.get("short.Eras");
    assert(strings(eras) == array(row[1]), locale.tag);
    assert(strings(bundle.get("MonthNames")) == array(row[2]), locale.tag);
    assert(strings(bundle.get("MonthAbbreviations")) == array(row[3]), locale.tag);
    assert([""] ~ strings(bundle.get("DayNames")) == array(row[4]), locale.tag);
    assert([""] ~ strings(bundle.get("DayAbbreviations")) == array(row[5]), locale.tag);
    assert(strings(bundle.get("AmPmMarkers"))[0 .. 2] == array(row[6]), locale.tag);
    assert(bundle.get("DateTimePatternChars").text == row[7], locale.tag);
    string[] dates;
    string[] times;
    foreach (i; 0 .. 4)
    {
        dates ~= style(bundle, "DatePatterns", i);
        times ~= style(bundle, "TimePatterns", i);
    }
    assert(dates == array(row[8]), locale.tag);
    assert(times == array(row[9]), locale.tag);
    const combined = [
        substitute(style(bundle, "DateTimePatterns", 0), times[0], dates[0]),
        substitute(style(bundle, "DateTimePatterns", 3), times[3], dates[3])
    ];
    assert(combined == array(row[10]), locale.tag);
    return true;
}

private void checkDates(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "dates.tsv")))
        if (checkDateRow(row, find(row[0])))
            ++checked;
    assert(checked > 120);
}

private immutable LocaleId[13] probes = [
    LocaleId("en"), LocaleId("en", null, "US"), LocaleId("fr", null, "CA"),
    LocaleId("zh", "Hant", "TW"), LocaleId("sr", "Latn", "RS"), LocaleId("de", null, "CH", "1996"),
    LocaleId("xx", null, "YY"), LocaleId("nb"), LocaleId(null, null, "419"),
    LocaleId("es", null, "419"), LocaleId("en", null, "US", "POSIX"),
    LocaleId("ja", null, "JP", null, true), LocaleId("en", "Qaaa")
];

// Locale.getDisplayString: an empty code displays as empty; a code no adapter names displays as itself.
private string display(LocaleId display, const(char)[] code, const(char)[] key)
{
    if (!code.length)
        return "";
    const name = localeName(display, key);
    assert(name.status != LookupStatus.unsupported);
    return name.found ? name.text : code.idup;
}

/// Checks the display names of the probe locales in the display locale of a names.tsv row.
void checkNameRow(const string[] row, const CorpusLocale locale)
{
    foreach (p, probe; probes)
    {
        const expected = array(row[1 + p]);
        assert(display(locale.id, probe.language, probe.language) == expected[1], locale.tag);
        assert(display(locale.id, probe.script, probe.script) == expected[2], locale.tag);
        assert(display(locale.id, probe.region, probe.region) == expected[3], locale.tag);
        assert(display(locale.id, probe.variant, "%%" ~ probe.variant) == expected[4], locale.tag);
    }
}

private void checkNames(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "names.tsv")))
    {
        checkNameRow(row, find(row[0]));
        ++checked;
    }
    assert(checked > 120);
    // With the complete set, a display locale whose names Flint does not keep is reported, not answered in English;
    // the java.base set answers it from root, as Java without jdk.localedata does.
    static if (set == "")
    {
        assert(localeName(LocaleId("fr"), "en").status == LookupStatus.unsupported);
        assert(formatDateBundle(LocaleId("de", null, "DE")).status == LookupStatus.unsupported);
    }
    else
        assert(localeName(LocaleId("fr"), "en").text == "English");
}

unittest
{
    inBothSets!checkDates();
}

unittest
{
    inBothSets!checkNames();
}
