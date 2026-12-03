// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Language partitions (flint.java.locale.languages, D-JDK-12) against Temurin 21.0.13+9: with one language family
registered, every corpus locale of its languages answers as the complete set does (tests/golden), and every other
locale as the java.base set does (tests/golden/base), down to the collation tailorings and the available locales.
Each of the 226 registration functions is checked alone, then registrations are combined.
+/
module flint.java.util.internal.locale.partition_test;

import flint.java.util.currency_test : checkCurrencyRow;
import flint.java.util.internal.locale.dates_names_test : checkDateRow, checkNameRow;
import flint.java.util.internal.locale.golden_support : CorpusLocale, corpus, rows;
import flint.java.util.internal.locale.language_registrations : registrations;
import flint.java.util.internal.locale.provider : LocaleId, LocaleTagList, LookupStatus,
    activeTables, availableLocaleTags,
    collationRules, currencySymbol, decimalFormatSymbolsData, localeName, numberBundle, registerLocaleTables;
import flint.java.util.internal.locale.provider_test : checkChainRow, checkCollationRow, checkNumberRow;

@safe:

/// One data set's goldens.
private struct Golden
{
    string[][] chains;
    string[][] numbers;
    string[][] currencies;
    string[][] dates;
    string[][] names;
    string[][] collation;
    string[][] available;

    static Golden of(string set)()
    {
        return Golden(rows(import(set ~ "chains.tsv")), rows(import(set ~ "numbers.tsv")),
                rows(import(set ~ "currencies.tsv")), rows(import(set ~ "dates.tsv")),
                rows(import(set ~ "names.tsv")), rows(import(set ~ "collation.tsv")),
                rows(import(set ~ "available.tsv")));
    }
}

private alias Selection = bool delegate(ref const CorpusLocale) @safe;

/// Checks the rows of `golden` whose locale `pick` selects: the bundle chains and number data, and with `all` the
/// currencies, dates and display names too. Returns the number of chains rows checked.
private size_t checkRows(ref const Golden golden, const CorpusLocale[string] byTag, scope Selection pick, bool all)
{
    size_t checked;
    foreach (row; golden.chains)
        if (pick(byTag[row[0]]))
        {
            checkChainRow(row, byTag[row[0]]);
            ++checked;
        }
    foreach (row; golden.numbers)
        if (pick(byTag[row[0]]))
            checkNumberRow(row, byTag[row[0]]);
    if (!all)
        return checked;
    foreach (row; golden.currencies)
        if (pick(byTag[row[0]]))
            checkCurrencyRow(row, byTag[row[0]]);
    foreach (row; golden.dates)
        if (pick(byTag[row[0]]))
            checkDateRow(row, byTag[row[0]]);
    foreach (row; golden.names)
        if (pick(byTag[row[0]]))
            checkNameRow(row, byTag[row[0]]);
    return checked;
}

/// The collation tailoring of every collation.tsv locale: the complete set's for the family's languages, java.base's
/// (none) for the others.
private void checkCollations(ref const Golden full, ref const Golden base, scope immutable(string)[] languages)
{
    import flint.java.util.currency_test : corpusLocale;

    foreach (i, row; full.collation)
    {
        assert(base.collation[i][0] == row[0]);
        checkCollationRow(listed(languages, corpusLocale(row[0]).getLanguage()) ? row : base.collation[i]);
    }
}

/// The available locales: java.base's and the family's (those of the complete set with its languages), as one set
/// sorted by language tag.
private void checkAvailable(const string[][] complete, scope immutable(string)[] languages)
{
    import flint.java.util.internal.locale.golden_support : field;
    import flint.java.util.internal.locale.provider : availableLocaleTags;
    import flint.java.util.locale : Locale;

    bool[string] expected;
    foreach (row; rows(import("base/available.tsv")))
        expected[field(row[0])] = false;
    foreach (row; complete)
    {
        const name = field(row[0]);
        size_t end;
        while (end < name.length && name[end] != '_')
            ++end;
        if (listed(languages, name[0 .. end]))
            expected[name] = false;
    }
    const list = availableLocaleTags();
    assert(list.length == expected.length, languages[0]);
    foreach (i; 0 .. list.length)
    {
        assert(i == 0 || list[i - 1] < list[i], list[i]);
        auto seen = Locale.forLanguageTag(list[i]).toString() in expected;
        assert(seen !is null && !*seen, languages[0] ~ " " ~ list[i]);
        *seen = true;
    }
}

private bool listed(scope immutable(string)[] languages, scope const(char)[] language)
{
    foreach (l; languages)
        if (l == language)
            return true;
    return false;
}

private CorpusLocale[string] corpusByTag()
{
    CorpusLocale[string] result;
    foreach (locale; corpus())
        result[locale.tag] = locale;
    return result;
}

unittest
{
    // Each registration function alone: its languages' locales as the complete set, every other one as java.base.
    const locales = corpusByTag();
    const full = Golden.of!""();
    const base = Golden.of!"base/"();
    scope (exit)
        registerLocaleTables(null);
    size_t owned;
    foreach (i, register; registrations)
    {
        registerLocaleTables(null);
        register();
        const languages = activeTables().languages;
        assert(languages.length);
        bool inside(ref const CorpusLocale locale)
        {
            return listed(languages, locale.id.language);
        }

        bool outside(ref const CorpusLocale locale)
        {
            return !inside(locale);
        }

        const checked = checkRows(full, locales, &inside, true);
        assert(checked, languages[0]);
        owned += checked;
        // The java.base answers do not depend on which family is registered: their full check runs for a sample.
        checkRows(base, locales, &outside, i % 25 == 0);
        checkCollations(full, base, languages);
        checkAvailable(full.available, languages);
    }
    assert(owned > 1000);
}

unittest
{
    import flint.java.locale.languages : registerEnglishLocales, registerFrenchLocales, registerGermanLocales;
    import flint.java.locale.all : registerAllLocales;

    scope (exit)
        registerLocaleTables(null);
    registerLocaleTables(null);
    const french = LocaleId("fr", null, "CA");
    const german = LocaleId("de", null, "CH");
    const british = LocaleId("en", null, "GB");
    // French alone: fr-CA is exact, de-CH and en-GB answer as without registration (root and en).
    registerFrenchLocales();
    assert(numberBundle(french).bundleKey == "fr__CA_");
    assert(decimalFormatSymbolsData(french, null)[2] == ";");
    assert(numberBundle(german).bundleKey == "___");
    assert(numberBundle(british).bundleKey == "en___");
    assert(localeName(german, "de").text == "German");
    assert(localeName(french, "fr").status == LookupStatus.unsupported);
    // Haitian Creole has no data of its own and answers from the French family: ht's parent is fr-HT.
    assert(numberBundle(LocaleId("ht")).bundleKey == "fr__HT_");
    // French has a COMPAT collation tailoring; Swedish answers with java.base's root rules.
    const frenchRules = collationRules(french, null);
    assert(frenchRules.length && collationRules(LocaleId("sv"), null).length == 0);
    const frenchAvailable = availableLocaleTags().length;
    // Adding German and English: each family answers for its own locales, the others keep theirs.
    registerGermanLocales();
    registerEnglishLocales();
    registerFrenchLocales();
    assert(numberBundle(german).bundleKey == "de__CH_");
    assert(numberBundle(british).bundleKey == "en__GB_");
    assert(numberBundle(french).bundleKey == "fr__CA_");
    assert(currencySymbol(british, "GBP").text == "£");
    assert(localeName(british, "de").text == "German");
    assert(numberBundle(LocaleId("hi", "Latn")).parent.bundleKey == "en__IN_");
    assert(numberBundle(LocaleId("it", null, "IT")).bundleKey == "___");
    assert(activeTables().languages[0] == "fr");
    assert(collationRules(french, null) == frenchRules);
    // The available locales: java.base's, French's, German's and English's, one sorted set whatever the order.
    string[] tags(LocaleTagList list)
    {
        string[] result;
        foreach (k; 0 .. list.length)
            result ~= list[k];
        return result;
    }

    const combined = tags(availableLocaleTags());
    assert(combined.length > frenchAvailable + 20);
    registerLocaleTables(null);
    registerEnglishLocales();
    registerFrenchLocales();
    registerGermanLocales();
    assert(tags(availableLocaleTags()) == combined);
    // The complete set replaces the partitions, and a partition registered after it changes nothing.
    registerAllLocales();
    assert(activeTables().languages is null);
    registerFrenchLocales();
    assert(activeTables().languages is null);
    assert(numberBundle(LocaleId("it", null, "IT")).bundleKey == "it___");
}
