// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Locale.getDisplayLanguage`, `getDisplayScript`, `getDisplayCountry`, `getDisplayVariant`, `getDisplayName` and
`getAvailableLocales` (flint.java.util.localedisplay) against Temurin 21.0.13+9 (tests/golden/names.tsv and
available.tsv), with the complete locale set and without it (D-JDK-12).
+/
module flint.java.util.internal.locale.display_test;

import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.internal.locale.golden_support : array, corpusLocaleOf, field, inBothSets,
    rows, withAllLocales;
import flint.java.util.internal.locale.provider : LocaleId, availableLocaleTags;
import flint.java.util.locale : Locale;
import flint.java.util.localedisplay : getAvailableLocales, getDisplayCountry, getDisplayLanguage,
    getDisplayName, getDisplayScript, getDisplayVariant;

@safe:

// GenLocaleData.PROBE_DISPLAY, in golden column order.
private immutable string[] probes = [
    "en", "en-US", "fr-CA", "zh-Hant-TW", "sr-Latn-RS", "de-CH-1996", "xx-YY", "nb", "und-419",
    "es-419", "en-US-POSIX", "ja-JP-u-ca-japanese", "en-Qaaa", "en-u-cu-eur", "en-u-cu-xyz",
    "en-GB-u-rg-uszzzz", "en-u-rg-zzzz", "de-u-co-phonebk-ka-shifted", "en-u-attr-ca-gregory",
    "en-u-ca", "@ja_JP_JP", "sl-rozaj-biske", "und-u-ca-japanese", "und-Latn", "@__POSIX",
    "fr-x-private"
];

// A golden tag as the generator reads it: a language tag, or @language_COUNTRY_variant for Locale.of.
private Locale localeOf(string tag)
{
    if (!tag.length || tag[0] != '@')
        return tag.length ? Locale.forLanguageTag(tag) : Locale.ROOT;
    string[3] parts;
    size_t part;
    foreach (c; tag[1 .. $])
        if (c == '_' && part < 2)
            ++part;
        else
            parts[part] ~= c;
    return Locale.of(parts[0], parts[1], parts[2]);
}

private void checkNames(string set)()
{
    Locale[] locales;
    foreach (probe; probes)
        locales ~= localeOf(probe);
    size_t checked;
    foreach (row; rows(import(set ~ "names.tsv")))
    {
        const display = localeOf(row[0]);
        assert(LocaleId.of(display) == corpusLocaleOf(row[0]).id, row[0]);
        assert(row.length == 1 + probes.length, row[0]);
        foreach (p, locale; locales)
        {
            const expected = array(row[1 + p]);
            const actual = [
                locale.getDisplayName(display), locale.getDisplayLanguage(display),
                locale.getDisplayScript(display), locale.getDisplayCountry(display),
                locale.getDisplayVariant(display)
            ];
            assert(actual == expected, row[0] ~ " " ~ probes[p] ~ ": " ~ actual[0] ~ " != " ~ expected[0]);
        }
        ++checked;
    }
    assert(checked > 120);
}

unittest
{
    inBothSets!checkNames();
}

unittest
{
    const french = Locale.FRENCH;
    // The complete set keeps root and English names only: another display locale throws rather than answer in
    // English, unless the answer needs no names.
    withAllLocales({
        bool thrown;
        try
            cast(void) Locale.US.getDisplayName(french);
        catch (UnsupportedOperationException)
            thrown = true;
        assert(thrown);
        assert(Locale.ROOT.getDisplayName(french) == "");
        assert(Locale.US.getDisplayVariant(french) == "");
    });
    // Without it, Java answers every display locale from root, as without jdk.localedata.
    assert(Locale.US.getDisplayName(french) == "English (United States)");
    assert(Locale.US.getDisplayCountry(french) == "United States");
    // The forms without a display locale use Locale.getDefault() (D-JDK-11).
    const defaults = Locale.getDefault();
    assert(Locale.JAPAN.getDisplayName() == Locale.JAPAN.getDisplayName(defaults));
    assert(Locale.JAPAN.getDisplayLanguage() == Locale.JAPAN.getDisplayLanguage(defaults));
    assert(Locale.JAPAN.getDisplayScript() == "");
    assert(Locale.JAPAN.getDisplayCountry() == Locale.JAPAN.getDisplayCountry(defaults));
    assert(Locale.JAPAN.getDisplayVariant() == "");
}

unittest
{
    // A Unicode tz type needs time-zone display names, which Flint does not keep (D-JDK-13).
    const zoned = Locale.forLanguageTag("en-u-tz-usnyc");
    bool thrown;
    try
        cast(void) zoned.getDisplayName(Locale.US);
    catch (UnsupportedOperationException)
        thrown = true;
    assert(thrown);
    assert(Locale.forLanguageTag("en-u-tz").getDisplayName(Locale.US) == "English (Time Zone: )");
}

// Java's order is unspecified and varies between runs: the contents must match, each locale once.
private void checkAvailable(string set)()
{
    bool[string] expected;
    foreach (row; rows(import(set ~ "available.tsv")))
        expected[field(row[0])] = false;
    const all = getAvailableLocales();
    assert(all.length == expected.length && availableLocaleTags().length == expected.length);
    foreach (locale; all)
    {
        const name = locale.toString();
        auto seen = name in expected;
        assert(seen !is null && !*seen, name);
        *seen = true;
    }
    assert(expected.length > (set == "" ? 1000 : 4));
}

unittest
{
    inBothSets!checkAvailable();
}
