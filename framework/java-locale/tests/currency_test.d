// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// java.util.Currency against Temurin 21.0.13+9 (tests/golden/currencies.tsv): each corpus locale's currency, and
/// the symbol and display name of fifteen currencies in it.
module flint.java.util.currency_test;

import flint.java.lang : IllegalArgumentException, UnsupportedOperationException;
import flint.java.util : Locale;
import flint.java.util.currency : Currency;
import flint.java.util.internal.locale.golden_support : CorpusLocale, array, corpusLocaleOf, inBothSets, rows;

@safe:

/// The Java locale of a corpus tag (`@language_COUNTRY_variant` is `Locale.of`).
Locale corpusLocale(string tag)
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

private immutable string[15] probes = [
    "USD", "EUR", "GBP", "JPY", "CHF", "INR", "CNY", "TWD", "XXX", "XAU", "BTN", "CAD", "AUD", "BRL",
    "EGP"
];

/// Checks `Currency` in the locale of a currencies.tsv row: its currency, and the symbols and display names of the
/// probe currencies. Returns whether the row has display names.
bool checkCurrencyRow(const string[] row, const CorpusLocale expected)
{
    const tag = row[0];
    const locale = corpusLocale(tag);
    // The flint:java Locale parses the tag as Java does.
    assert(locale.getLanguage() == expected.id.language, tag);
    assert(locale.getScript() == expected.id.script, tag);
    assert(locale.getCountry() == expected.id.region, tag);
    assert(locale.getVariant() == expected.id.variant, tag);
    assert(locale.hasExtensions() == expected.id.extensions, tag);

    string code;
    try
    {
        const currency = Currency.getInstance(locale);
        code = currency.isNull ? "-" : currency.get.getCurrencyCode();
    }
    catch (IllegalArgumentException)
        code = "!";
    assert(code == row[1], tag ~ ": " ~ code ~ " != " ~ row[1]);

    const symbols = array(row[2]);
    foreach (p, probe; probes)
        assert(Currency.getInstance(probe).getSymbol(locale) == symbols[p],
                tag ~ " " ~ probe ~ " " ~ Currency.getInstance(probe).getSymbol(locale) ~ " != " ~ symbols[p]);
    if (row[3] == "-")
    {
        bool refused;
        try
            Currency.getInstance("USD").getDisplayName(locale);
        catch (UnsupportedOperationException)
            refused = true;
        assert(refused, tag);
        return false;
    }
    const names = array(row[3]);
    foreach (p, probe; probes)
        assert(Currency.getInstance(probe).getDisplayName(locale) == names[p], tag ~ " " ~ probe);
    return true;
}

private void checkCurrencies(string set)()
{
    size_t named;
    foreach (row; rows(import(set ~ "currencies.tsv")))
    {
        const expected = corpusLocaleOf(row[0]);
        if (checkCurrencyRow(row, expected))
            ++named;
    }
    assert(named > 100);
}

unittest
{
    const usd = Currency.getInstance("USD");
    assert(usd.getCurrencyCode() == "USD" && usd.toString() == "USD");
    assert(usd.getDefaultFractionDigits() == 2 && usd.getNumericCode() == 840);
    assert(usd.getNumericCodeAsString() == "840");
    assert(Currency.getInstance("ALL").getNumericCodeAsString() == "008");
    assert(Currency.getInstance("XAU").getDefaultFractionDigits() == -1);
    assert(Currency.getInstance("JPY").getDefaultFractionDigits() == 0);
    assert(usd == Currency.getInstance(Locale.US).get);
    assert(Currency.getAvailableCurrencies().length == 233);

    string message(string code)
    {
        try
            Currency.getInstance(code);
        catch (IllegalArgumentException e)
            return e.msg;
        return null;
    }

    assert(message("US") == "The input currency code: \"US\" must have a length of 3 characters");
    assert(message("ZZZ") == "The input currency code: \"ZZZ\" is not a valid ISO 4217 code");
    try
    {
        Currency.getInstance(Locale.of("en", "ZZ"));
        assert(false);
    }
    catch (IllegalArgumentException e)
        assert(e.msg == "The country of the input locale: \"en_ZZ\" is not a valid ISO 3166 country code");
}

unittest
{
    inBothSets!checkCurrencies();
}
