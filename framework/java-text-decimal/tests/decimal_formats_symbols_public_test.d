/// The public DecimalFormatSymbols over the locale provider engine, against Temurin 21.0.13+9. The internal fixtures live in
/// decimalformatsymbols_test.
module flint.java.text.decimal_formatsymbols_public_test;

import flint.java.lang : NullPointerException;
import flint.java.text.decimalformatsymbols : DecimalFormatSymbols;
import flint.java.util : Locale;
import flint.java.util.currency : Currency;

@safe:

@("ROOT, English and US instances expose the pinned symbols") unittest
{
    foreach (locale; [Locale.ROOT, Locale.ENGLISH, Locale.US])
    {
        auto symbols = DecimalFormatSymbols.getInstance(locale);
        assert(symbols.getZeroDigit() == '0');
        assert(symbols.getDecimalSeparator() == '.');
        assert(symbols.getGroupingSeparator() == ',');
        assert(symbols.getPerMill() == '\u2030');
        assert(symbols.getPercent() == '%');
        assert(symbols.getDigit() == '#');
        assert(symbols.getPatternSeparator() == ';');
        assert(symbols.getMinusSign() == '-');
        assert(symbols.getMonetaryDecimalSeparator() == '.');
        assert(symbols.getMonetaryGroupingSeparator() == ',');
        assert(symbols.getExponentSeparator() == "E");
        assert(symbols.getInfinity() == "∞");
        assert(symbols.getNaN() == "NaN");
    }
}

@("US carries the dollar currency; ROOT and English carry the generic sign") unittest
{
    auto us = DecimalFormatSymbols.getInstance(Locale.US);
    assert(us.getCurrencySymbol() == "$");
    assert(us.getInternationalCurrencySymbol() == "USD");
    auto root = DecimalFormatSymbols.getInstance(Locale.ROOT);
    assert(root.getCurrencySymbol() == "¤");
    assert(root.getInternationalCurrencySymbol() == "XXX");
}

@("Every CLDR locale and the synthetic corpus give Temurin's symbols, with and without the complete set") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    // java-locale/tests/golden/numbers.tsv: Temurin 21.0.13+9's DecimalFormatSymbols for 1,106 locales.
    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    assert(checkSymbols!"numbers.tsv"() > 1100);
    // base/numbers.tsv: the same Temurin with --limit-modules java.base, which has root and English data only.
    registerLocaleTables(null);
    assert(checkSymbols!"base/numbers.tsv"() > 200);
}

private size_t checkSymbols(string golden)()
{
    size_t checked;
    foreach (line; lines(import(golden)))
    {
        const fields = split(line, '\t');
        const symbols = DecimalFormatSymbols.getInstance(corpusLocale(fields[0]));
        const chars = split(fields[3], ' ');
        const wchar[11] expected = [
            hex(chars[0]), hex(chars[1]), hex(chars[2]), hex(chars[3]), hex(chars[4]),
            hex(chars[5]), hex(chars[6]), hex(chars[7]), hex(chars[8]), hex(chars[9]), hex(chars[10])
        ];
        const wchar[11] actual = [
            symbols.getZeroDigit(), symbols.getDecimalSeparator(), symbols.getGroupingSeparator(),
            symbols.getPatternSeparator(), symbols.getPercent(), symbols.getPerMill(),
            symbols.getMinusSign(), symbols.getDigit(), 'E',
            symbols.getMonetaryDecimalSeparator(), symbols.getMonetaryGroupingSeparator()
        ];
        assert(actual == expected, fields[0]);
        assert(symbols.getInfinity() == fields[4], fields[0]);
        assert(symbols.getNaN() == fields[5], fields[0]);
        assert(symbols.getExponentSeparator() == fields[6], fields[0]);
        assert(symbols.getCurrencySymbol() == fields[7], fields[0] ~ ": " ~ symbols.getCurrencySymbol());
        assert(symbols.getInternationalCurrencySymbol() == fields[8], fields[0]);
        ++checked;
    }
    return checked;
}

@("getAvailableLocales lists Temurin's locales, with and without the complete set") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    // java-locale/tests/golden/available.tsv: Locale.toString() of each locale, sorted (\N for root). Java's order is
    // unspecified and varies between runs, so the contents are compared, each locale once.
    static void check(string golden)(size_t minimum)
    {
        bool[string] expected;
        foreach (line; lines(import(golden)))
            expected[line == `\N` ? "" : line] = false;
        const locales = DecimalFormatSymbols.getAvailableLocales();
        assert(locales.length == expected.length && locales.length >= minimum);
        foreach (locale; locales)
        {
            auto seen = locale.toString() in expected;
            assert(seen !is null && !*seen, locale.toString());
            *seen = true;
        }
    }

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    check!"available.tsv"(1000);
    registerLocaleTables(null);
    check!"base/available.tsv"(5);
}

@("Setters update the texts and the currency as Java does") unittest
{
    auto symbols = DecimalFormatSymbols.getInstance(Locale.US);
    assert(symbols.getLocale() == Locale.US);
    assert(symbols.getCurrency().get.getCurrencyCode() == "USD");
    symbols.setPercent('\u066A');
    assert(symbols.getPercentText() == "\u066A");
    symbols.setCurrency(Currency.getInstance("EUR"));
    assert(symbols.getCurrencySymbol() == "\u20AC" && symbols.getInternationalCurrencySymbol() == "EUR");
    symbols.setInternationalCurrencySymbol("NOPE");
    assert(symbols.getCurrency().isNull && symbols.getInternationalCurrencySymbol() == "NOPE");
    assert(symbols.getCurrencySymbol() == "\u20AC");
    auto root = DecimalFormatSymbols.getInstance(Locale.ROOT);
    assert(root.getCurrency().get.getCurrencyCode() == "XXX");
    assert(root.getCurrencySymbol() == "\u00A4");
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    auto arabic = DecimalFormatSymbols.getInstance(Locale.forLanguageTag("ar-EG"));
    assert(arabic.getMinusSignText() == "\u061C-" && arabic.getMinusSign() == '-');
    assert(DecimalFormatSymbols.getInstance(Locale.US) == DecimalFormatSymbols.getInstance(Locale.US));
    assert(DecimalFormatSymbols.getInstance(Locale.US)
            .hashCode() == DecimalFormatSymbols.getInstance(Locale.US).hashCode());
    assert(DecimalFormatSymbols.getInstance(Locale.US) != DecimalFormatSymbols.getInstance(Locale.UK));
    bool threw;
    try
        symbols.setExponentSeparator(null);
    catch (NullPointerException)
        threw = true;
    assert(threw);
}

private string[] lines(string text)
{
    string[] result;
    foreach (line; split(text, '\n'))
        if (line.length && line[0] != '#')
            result ~= line;
    return result;
}

private string[] split(string text, char separator)
{
    string[] result;
    size_t from;
    foreach (i, c; text)
        if (c == separator)
        {
            result ~= text[from .. i];
            from = i + 1;
        }
    result ~= text[from .. $];
    return result;
}

private wchar hex(string digits)
{
    uint value;
    foreach (c; digits)
        value = value * 16 + (c <= '9' ? c - '0' : c - 'a' + 10);
    return cast(wchar) value;
}

private Locale corpusLocale(string tag)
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

@("A copy is independent of the original") unittest
{
    auto original = DecimalFormatSymbols.getInstance(Locale.US);
    auto copy = original.copy();
    copy.setZeroDigit('1');
    assert(copy.getZeroDigit() == '1');
    assert(original.getZeroDigit() == '0');
}
