// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// The locale provider engine against Temurin 21.0.13+9 (goldens from tools/GenLocaleData.java): the bundle chains
/// Java loads for every CLDR locale and the synthetic corpus, and the raw number data LocaleResources returns.
module flint.java.util.internal.locale.provider_test;

import flint.java.util.internal.locale.golden_support : CorpusLocale, array, corpus, inBothSets,
    rows, withAllLocales, corpusLocaleOf;
import flint.java.util.internal.locale.provider;

@safe:

private string chainOf(BundleRef bundle)
{
    string result;
    for (; bundle.status == LookupStatus.found; bundle = bundle.parent)
        result ~= (result.length ? " " : "") ~ bundle.bundleKey;
    return result;
}

private bool english(string chain)
{
    return chain == "___" || (chain.length > 3 && chain[0 .. 3] == "en_");
}

/// Checks the engine's bundle chains for `locale` against its chains.tsv row.
void checkChainRow(const string[] row, const CorpusLocale locale)
{
    assert(locale.tag == row[0]);
    const id = locale.id;
    assert(chainOf(numberBundle(id)) == row[8], locale.tag ~ ": numbers " ~ chainOf(numberBundle(id)));
    assert(chainOf(currencySymbolBundle(id)) == row[9], locale.tag ~ ": symbols");
    // Partial stores answer for root and English chains and report the others.
    const dates = dateBundle(id);
    assert(english(row[8]) ? chainOf(dates) == row[8] : dates.status == LookupStatus.unsupported, locale.tag);
    const names = localeNameBundle(id);
    assert(english(row[10]) ? chainOf(names) == row[10] : names.status == LookupStatus.unsupported, locale.tag);
    const currencyNames = currencyNameBundle(id);
    assert(english(row[9])
            ? chainOf(currencyNames) == row[9] : currencyNames.status == LookupStatus.unsupported, locale.tag);
}

private void checkChains(string set)()
{
    size_t checked;
    const locales = corpus();
    foreach (i, row; rows(import(set ~ "chains.tsv")))
    {
        checkChainRow(row, locales[i]);
        ++checked;
    }
    assert(checked > 1000);
}

private string[] strings(LocaleStrings value)
{
    if (!value.found)
        return null;
    string[] result;
    foreach (i; 0 .. value.length)
        result ~= value[i];
    return result;
}

/// Checks the raw number data the format adapter gives `locale` against its numbers.tsv row.
void checkNumberRow(const string[] row, const CorpusLocale locale)
{
    assert(locale.tag == row[0]);
    // LocaleResources reads nu from the locale itself, not from a region override.
    assert(strings(decimalFormatSymbolsData(locale.id, locale.nu)) == array(row[1]), locale.tag);
    assert(strings(numberPatterns(locale.id, locale.nu)) == array(row[2]), locale.tag);
}

private void checkNumbers(string set)()
{
    foreach (row; rows(import(set ~ "numbers.tsv")))
    {
        const locale = corpusLocaleOf(row[0]);
        checkNumberRow(row, locale);
    }
}

unittest
{
    withAllLocales(() {
        // A locale with an rg override reads its symbols from the override region's chain.
        char[2] buffer;
        auto id = LocaleId("en", null, null, null, true);
        id.region = regionOverride("gbzzzz", buffer);
        assert(numberBundle(id).bundleKey == "en__GB_");
        assert(currencySymbol(id, "GBP").text == "£");
        // Unknown keys and numbering systems fall back as LocaleResources does.
        auto english = LocaleId("en");
        assert(!numberBundle(english).get("NoSuchKey").found);
        assert(decimalFormatSymbolsData(english, "foo")[4] == "0");
        assert(decimalFormatSymbolsData(english, "deva")[4] == "०");
        assert(currencyDisplayName(english, "USD").text == "US Dollar");
        assert(localeName(english, "fr").text == "French");
        assert(localeName(LocaleId("fr"), "fr").status == LookupStatus.unsupported);
    });
}

unittest
{
    withAllLocales(() {
        // The root and English fast paths give what the tables give.
        foreach (id; [
            LocaleId(), LocaleId("en"), LocaleId("en", null, "US"),
            LocaleId("en", null, "US", null, true)
        ])
        {
            assert(strings(decimalFormatSymbolsData(id, null)) == strings(tableNumberStrings(id,
                null, "NumberElements")));
            assert(strings(numberPatterns(id, null)) == strings(tableNumberStrings(id, null, "NumberPatterns")));
            assert(strings(currencySymbol(id, "USD")) == strings(tableCurrencySymbol(id, "USD")));
        }
    });
    // The root and English fast paths give what the tables give.
    foreach (id; [
        LocaleId(), LocaleId("en"), LocaleId("en", null, "US"), LocaleId("en", null, "US", null, true)
    ])
    {
        assert(strings(decimalFormatSymbolsData(id, null)) == strings(tableNumberStrings(id, null, "NumberElements")));
        assert(strings(numberPatterns(id, null)) == strings(tableNumberStrings(id, null, "NumberPatterns")));
        assert(strings(currencySymbol(id, "USD")) == strings(tableCurrencySymbol(id, "USD")));
    }
    // Without a registered set, every corpus locale that java.base serves from CLDR root or en takes the fast path,
    // and gets what the tables give; the others read the tables.
    size_t constant;
    foreach (locale; corpus())
    {
        const common = formatCommonData(locale.id);
        if (common == CommonData.none)
            continue;
        ++constant;
        assert(strings(decimalFormatSymbolsData(locale.id,
                null)) == strings(tableNumberStrings(locale.id, null, "NumberElements")), locale.tag);
        assert(strings(numberPatterns(locale.id, null)) == strings(tableNumberStrings(locale.id,
                null, "NumberPatterns")), locale.tag);
        assert(numberBundle(locale.id).bundleKey == (common == CommonData.root ? "___" : "en___"), locale.tag);
    }
    assert(constant > 750);
    assert(formatCommonData(LocaleId("en", null, "US", "POSIX")) == CommonData.none);
    assert(formatCommonData(LocaleId(null, "Latn")) == CommonData.none);
    assert(formatCommonData(LocaleId("en", "Dsrt")) == CommonData.none);
    withAllLocales(() {
        assert(formatCommonData(LocaleId("fr")) == CommonData.none);
        assert(formatCommonData(LocaleId("en", null, "GB")) == CommonData.none);
        assert(formatCommonData(LocaleId("en", null, "US")) == CommonData.english);
    });
}

unittest
{
    inBothSets!checkChains();
}

unittest
{
    inBothSets!checkNumbers();
}

@("Collation rules: root's empty rules without the complete set, the COMPAT tailorings with it") unittest
{
    assert(collationRules(LocaleId("sv"), null).length == 0);
    assert(collationRules(LocaleId("zh", null, "TW"), null).length == 0);
    withAllLocales(() {
        // UTF-8 lengths of Java's 89 and 100 UTF-16 units.
        const swedish = collationRules(LocaleId("sv"), null);
        const traditional = collationRules(LocaleId("sv", null, "SE"), "trad");
        assert(swedish.length && traditional.length && swedish != traditional);
        assert(collationRules(LocaleId("sv"), "standard") == swedish);
        assert(collationRules(LocaleId("sv"), "STANDARD") == swedish);
        // A co type the chain has no Rule.<type> entry for gives empty rules, as Java's getCollationData does.
        assert(collationRules(LocaleId("es"), "trad") is null);
        const spanish = collationRules(LocaleId("es"), null);
        assert(spanish.length && collationRules(LocaleId("es", null, "AR"), null) == spanish);
        // A locale without a tailoring reaches root's empty rules.
        assert(collationRules(LocaleId("de"), null).length == 0);
        // zh_HK's bundle reads zh_TW's rules; the CN region and the Hant script lead to zh and zh_TW.
        const hongKong = collationRules(LocaleId("zh", null, "HK"), null);
        assert(hongKong.length && hongKong == collationRules(LocaleId("zh", null, "TW"), null));
        assert(collationRules(LocaleId("zh", "Hant"), null) == hongKong);
        assert(collationRules(LocaleId("zh", null, "CN"), null) == collationRules(LocaleId("zh"), null));
        assert(collationRules(LocaleId("nn", null, "NO"), null) == collationRules(LocaleId("no"), null));
    });
}

/// Checks the engine's collation tailoring for the locale of a collation.tsv row (`LocaleResources.getCollationData`
/// of the adapter `Collator.getInstance` uses), and returns that locale's language.
string checkCollationRow(const string[] row)
{
    import flint.java.util.currency_test : corpusLocale;
    import flint.java.util.internal.locale.golden_support : javaLengthAndHash;

    const locale = corpusLocale(row[0]);
    const co = locale.getUnicodeLocaleType("co");
    const rules = collationRules(LocaleId.of(locale), co.isNull ? null : co.get);
    const expected = [cast(int) number(row[1]), cast(int) number(row[2])];
    assert(javaLengthAndHash(rules) == expected, row[0]);
    return locale.getLanguage();
}

private long number(string text)
{
    long value;
    const negative = text.length && text[0] == '-';
    foreach (c; text[negative .. $])
        value = value * 10 + (c - '0');
    return negative ? -value : value;
}

private void checkCollations(string set)()
{
    size_t checked;
    foreach (row; rows(import(set ~ "collation.tsv")))
    {
        checkCollationRow(row);
        ++checked;
    }
    assert(checked > 1100);
}

unittest
{
    inBothSets!checkCollations();
}
