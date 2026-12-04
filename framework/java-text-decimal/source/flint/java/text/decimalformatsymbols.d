// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.text.DecimalFormatSymbols` (ported from OpenJDK 21.0.13's `java/text/DecimalFormatSymbols.java`, Modified by
the Flint authors): the numeric and currency symbols a `DecimalFormat` formats and parses with.

`initialize` and `initializeCurrency` read the locale provider engine (flint:java-locale), with the numbering-system
(`nu`), region (`rg`) and currency (`cu`) extensions. Unregistered, the engine answers as a Java runtime without
jdk.localedata (root and English); once the composition root calls `flint.java.locale.all.registerAllLocales()`,
every CLDR locale gets Temurin's symbols (D-JDK-12). The currency is resolved when the object is built rather
than on first use; no public result differs. Java's identity hash of the currency enters `hashCode` as the
currency's table index (R11).
+/
module flint.java.text.decimalformatsymbols;

import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.text.internal.decimalformatsymbols : DecimalSymbolData;
import flint.java.util.currency : Currency;
import flint.java.util.locale : Locale;
import std.typecons : Nullable;

@safe:

/// Java's `DecimalFormatSymbols`: a locale's symbols, which setters may change.
class DecimalFormatSymbols
{
    private DecimalSymbolData data;
    private Locale locale;
    private Nullable!Currency currency;
    private string percentText = "%";
    private string perMillText = "‰";
    private string minusSignText = "-";
    private wchar exponential = 'E';

    /// The symbols of the default locale (D-JDK-11: `Locale.getDefault()`, not the FORMAT category default).
    this()
    {
        this(Locale.getDefault());
    }

    /// The symbols of `locale`.
    this(const Locale locale)
    {
        initialize(locale);
        initializeCurrency(locale);
    }

    /// A copy of `other`; the copy is independent of the original.
    this(const DecimalFormatSymbols other) pure nothrow @nogc
    {
        copyFrom(other);
    }

    private this(DecimalSymbolData symbols) pure nothrow @nogc
    {
        data = symbols;
    }

    private void copyFrom(const DecimalFormatSymbols other) pure nothrow @nogc
    {
        data = other.data;
        locale = other.locale;
        currency = other.currency;
        percentText = other.percentText;
        perMillText = other.perMillText;
        minusSignText = other.minusSignText;
        exponential = other.exponential;
    }

    /// The raw symbol data, for the DecimalFormat renderers in this package.
    package(flint.java.text) const(DecimalSymbolData)* raw() const pure nothrow @nogc
    {
        return &data;
    }

    /// The symbols for a raw data record (no locale or currency), for the DecimalFormat in this package.
    package(flint.java.text) static DecimalFormatSymbols from(DecimalSymbolData symbols) @safe
    {
        return new DecimalFormatSymbols(symbols);
    }

    /// Java's `DecimalFormatSymbols.getAvailableLocales()`: the format services' provider pool locales, which are
    /// `Locale.getAvailableLocales()`'s. Java's order is unspecified and varies between runs; Flint's is by language
    /// tag. Without the complete locale set (D-JDK-12) these are java.base's: en, en_US_#Latn, en_US, en_US_POSIX and
    /// root.
    static Locale[] getAvailableLocales()
    {
        import flint.java.util.internal.locale.provider : availableLocaleTags;

        const tags = availableLocaleTags();
        auto result = new Locale[tags.length];
        foreach (i, ref locale; result)
            locale = Locale.forLanguageTag(tags[i]);
        return result;
    }

    /// Java's `DecimalFormatSymbols.getInstance()`: the default locale's symbols.
    static DecimalFormatSymbols getInstance()
    {
        return new DecimalFormatSymbols(Locale.getDefault());
    }

    /// Java's `DecimalFormatSymbols.getInstance(locale)`.
    static DecimalFormatSymbols getInstance(const Locale locale)
    {
        return new DecimalFormatSymbols(locale);
    }

    /// The locale these symbols were made for.
    Locale getLocale() const pure nothrow @nogc
    {
        return locale;
    }

    /// The zero digit.
    wchar getZeroDigit() const pure nothrow @nogc
    {
        return data.zeroDigit;
    }

    /// Set the zero digit.
    void setZeroDigit(wchar zeroDigit) pure nothrow @nogc
    {
        data.zeroDigit = zeroDigit;
    }

    /// The grouping separator.
    wchar getGroupingSeparator() const pure nothrow @nogc
    {
        return data.groupingSeparator;
    }

    /// Set the grouping separator.
    void setGroupingSeparator(wchar groupingSeparator) pure nothrow @nogc
    {
        data.groupingSeparator = groupingSeparator;
    }

    /// The decimal separator.
    wchar getDecimalSeparator() const pure nothrow @nogc
    {
        return data.decimalSeparator;
    }

    /// Set the decimal separator.
    void setDecimalSeparator(wchar decimalSeparator) pure nothrow @nogc
    {
        data.decimalSeparator = decimalSeparator;
    }

    /// The per-mille sign.
    wchar getPerMill() const pure nothrow @nogc
    {
        return data.perMill;
    }

    /// Set the per-mille sign; its text becomes that character.
    void setPerMill(wchar perMill) pure nothrow
    {
        data.perMill = perMill;
        perMillText = text(perMill);
    }

    /// The percent sign.
    wchar getPercent() const pure nothrow @nogc
    {
        return data.percent;
    }

    /// Set the percent sign; its text becomes that character.
    void setPercent(wchar percent) pure nothrow
    {
        data.percent = percent;
        percentText = text(percent);
    }

    /// The digit placeholder.
    wchar getDigit() const pure nothrow @nogc
    {
        return data.digit;
    }

    /// Set the digit placeholder.
    void setDigit(wchar digit) pure nothrow @nogc
    {
        data.digit = digit;
    }

    /// The pattern separator.
    wchar getPatternSeparator() const pure nothrow @nogc
    {
        return data.patternSeparator;
    }

    /// Set the pattern separator.
    void setPatternSeparator(wchar patternSeparator) pure nothrow @nogc
    {
        data.patternSeparator = patternSeparator;
    }

    /// The infinity string.
    string getInfinity() const pure nothrow @nogc
    {
        return data.infinity;
    }

    /// Set the infinity string.
    void setInfinity(string infinity) pure nothrow @nogc
    {
        data.infinity = infinity;
    }

    /// The NaN string.
    string getNaN() const pure nothrow @nogc
    {
        return data.nan;
    }

    /// Set the NaN string.
    void setNaN(string NaN) pure nothrow @nogc
    {
        data.nan = NaN;
    }

    /// The minus sign.
    wchar getMinusSign() const pure nothrow @nogc
    {
        return data.minusSign;
    }

    /// Set the minus sign; its text becomes that character.
    void setMinusSign(wchar minusSign) pure nothrow
    {
        data.minusSign = minusSign;
        minusSignText = text(minusSign);
    }

    /// The currency symbol.
    string getCurrencySymbol() const pure nothrow @nogc
    {
        return data.currencySymbol;
    }

    /// Set the currency symbol.
    void setCurrencySymbol(string currency) pure nothrow @nogc
    {
        data.currencySymbol = currency;
    }

    /// The ISO 4217 code of the currency.
    string getInternationalCurrencySymbol() const pure nothrow @nogc
    {
        return data.internationalCurrencySymbol;
    }

    /++
    Set the ISO 4217 code. A valid code also sets the currency and its symbol in the default locale (Java's DISPLAY
    default; D-JDK-11); any other code clears the currency and keeps the symbol.
    +/
    void setInternationalCurrencySymbol(string currencyCode)
    {
        data.internationalCurrencySymbol = currencyCode;
        currency = Nullable!Currency.init;
        if (currencyCode !is null)
        {
            try
            {
                const found = Currency.getInstance(currencyCode);
                currency = found;
                data.currencySymbol = found.getSymbol();
            }
            catch (IllegalArgumentException e)
            {
            }
        }
    }

    /// The currency, or null after `setInternationalCurrencySymbol` with an invalid code (R5).
    Nullable!Currency getCurrency() const pure nothrow @nogc
    {
        return currency;
    }

    /// Set the currency: its code, and its symbol in this object's locale.
    void setCurrency(Currency currency)
    {
        this.currency = currency;
        data.internationalCurrencySymbol = currency.getCurrencyCode();
        data.currencySymbol = currency.getSymbol(locale);
    }

    /// The monetary decimal separator.
    wchar getMonetaryDecimalSeparator() const pure nothrow @nogc
    {
        return data.monetaryDecimalSeparator;
    }

    /// Set the monetary decimal separator.
    void setMonetaryDecimalSeparator(wchar sep) pure nothrow @nogc
    {
        data.monetaryDecimalSeparator = sep;
    }

    /// The exponent separator.
    string getExponentSeparator() const pure nothrow @nogc
    {
        return data.exponentSeparator;
    }

    /// Set the exponent separator; null throws `NullPointerException`.
    void setExponentSeparator(string exp)
    {
        if (exp is null)
            throw new NullPointerException();
        data.exponentSeparator = exp;
    }

    /// The monetary grouping separator.
    wchar getMonetaryGroupingSeparator() const pure nothrow @nogc
    {
        return data.monetaryGroupingSeparator;
    }

    /// Set the monetary grouping separator.
    void setMonetaryGroupingSeparator(wchar monetaryGroupingSeparator) pure nothrow @nogc
    {
        data.monetaryGroupingSeparator = monetaryGroupingSeparator;
    }

    /// Java's package-private exponent character.
    package(flint.java.text) wchar getExponentialSymbol() const pure nothrow @nogc
    {
        return exponential;
    }

    /// Java's package-private per-mille text.
    package(flint.java.text) string getPerMillText() const pure nothrow @nogc
    {
        return perMillText;
    }

    /// Java's package-private percent text.
    package(flint.java.text) string getPercentText() const pure nothrow @nogc
    {
        return percentText;
    }

    /// Java's package-private minus sign text.
    package(flint.java.text) string getMinusSignText() const pure nothrow @nogc
    {
        return minusSignText;
    }

    /// Java's `clone`: an independent copy (R23: typed, not `Object`).
    DecimalFormatSymbols clone() const pure nothrow
    {
        return new DecimalFormatSymbols(this);
    }

    /// A copy of the symbols, for `DecimalFormat.getDecimalFormatSymbols`.
    DecimalFormatSymbols copy() const pure nothrow
    {
        return clone();
    }

    /// Equal symbols, texts, currency and locale.
    bool equals(const DecimalFormatSymbols other) const pure nothrow @nogc
    {
        if (other is null)
            return false;
        if (this is other)
            return true;
        return sameCharacters(other) && sameTexts(other) && currency == other.currency && locale == other.locale;
    }

    private bool sameCharacters(const DecimalFormatSymbols other) const pure nothrow @nogc
    {
        const a = &data;
        const b = &other.data;
        return a.zeroDigit == b.zeroDigit && a.groupingSeparator == b.groupingSeparator
            && a.decimalSeparator == b.decimalSeparator && a.percent == b.percent
            && a.perMill == b.perMill && a.digit == b.digit && a.minusSign == b.minusSign
            && a.patternSeparator == b.patternSeparator && a.monetaryDecimalSeparator == b.monetaryDecimalSeparator
            && a.monetaryGroupingSeparator == b.monetaryGroupingSeparator;
    }

    private bool sameTexts(const DecimalFormatSymbols other) const pure nothrow @nogc
    {
        return percentText == other.percentText && perMillText == other.perMillText
            && minusSignText == other.minusSignText && data.infinity == other.data.infinity
            && data.nan == other.data.nan && data.currencySymbol == other.data.currencySymbol
            && data.internationalCurrencySymbol == other.data.internationalCurrencySymbol
            && data.exponentSeparator == other.data.exponentSeparator;
    }

    /// `Objects.hash` over the same fields `equals` compares.
    int hashCode() const pure nothrow @nogc
    {
        import flint.java.lang.string : stringHashCode;

        int h = 1;
        void mix(int value)
        {
            h = 31 * h + value;
        }

        mix(data.zeroDigit);
        mix(data.groupingSeparator);
        mix(data.decimalSeparator);
        mix(data.percent);
        mix(stringHashCode(percentText));
        mix(data.perMill);
        mix(stringHashCode(perMillText));
        mix(data.digit);
        mix(data.minusSign);
        mix(stringHashCode(minusSignText));
        mix(data.patternSeparator);
        mix(stringHashCode(data.infinity));
        mix(stringHashCode(data.nan));
        mix(stringHashCode(data.currencySymbol));
        mix(stringHashCode(data.internationalCurrencySymbol));
        mix(currency.isNull ? 0 : currency.get.hashCode());
        mix(data.monetaryDecimalSeparator);
        mix(data.monetaryGroupingSeparator);
        mix(stringHashCode(data.exponentSeparator));
        mix(locale.hashCode());
        return h;
    }

    /// `==` through an `Object` reference calls `equals`.
    override bool opEquals(Object other)
    {
        auto symbols = cast(DecimalFormatSymbols) other;
        return symbols !is null && equals(symbols);
    }

    /// Associative arrays hash with `hashCode`.
    override size_t toHash() nothrow
    {
        return cast(uint) hashCode();
    }

    // Java's initialize(Locale): the NumberElements of the locale, after its region override unless it names a
    // numbering system.
    private void initialize(const Locale locale)
    {
        import flint.java.util.internal.locale.provider : LocaleId, decimalFormatSymbolsData, regionOverride;

        this.locale = locale;
        const nu = locale.getUnicodeLocaleType("nu");
        char[2] buffer;
        const(char)[] region;
        if (nu.isNull)
        {
            const rg = locale.getUnicodeLocaleType("rg");
            region = rg.isNull ? null : regionOverride(rg.get, buffer);
        }
        scope id = LocaleId.of(locale);
        if (region !is null)
            id.region = region;
        const numberElements = decimalFormatSymbolsData(id, nu.isNull ? null : nu.get);
        assert(numberElements.length >= 11, "NumberElements");

        data.decimalSeparator = charAt0(numberElements[0]);
        data.groupingSeparator = charAt0(numberElements[1]);
        data.patternSeparator = charAt0(numberElements[2]);
        percentText = numberElements[3];
        data.percent = findNonFormatChar(percentText, '%');
        data.zeroDigit = charAt0(numberElements[4]);
        data.digit = charAt0(numberElements[5]);
        minusSignText = numberElements[6];
        data.minusSign = findNonFormatChar(minusSignText, '-');
        exponential = charAt0(numberElements[7]);
        data.exponentSeparator = numberElements[7];
        perMillText = numberElements[8];
        data.perMill = findNonFormatChar(perMillText, '‰');
        data.infinity = numberElements[9];
        data.nan = numberElements[10];

        // Monetary separators may be missing in the bundles.
        data.monetaryDecimalSeparator = numberElements.length < 12 || numberElements[11].length == 0
            ? data.decimalSeparator : charAt0(numberElements[11]);
        data.monetaryGroupingSeparator = numberElements.length < 13 || numberElements[12].length == 0
            ? data.groupingSeparator : charAt0(numberElements[12]);
    }

    // Java's initializeCurrency(Locale): the currency of the locale's country (after its cu and rg types) and its
    // symbol there, or XXX and the generic sign.
    private void initializeCurrency(const Locale locale)
    {
        Nullable!Currency found;
        if (locale.getCountry().length)
        {
            try
                found = Currency.getInstance(locale);
            catch (IllegalArgumentException e)
            {
                // Use the default values below for compatibility.
            }
        }
        if (!found.isNull)
        {
            currency = found;
            data.internationalCurrencySymbol = found.get.getCurrencyCode();
            data.currencySymbol = found.get.getSymbol(locale);
        }
        else
        {
            data.internationalCurrencySymbol = "XXX";
            currency = Currency.getInstance("XXX");
            data.currencySymbol = "¤";
        }
    }

    // Java's findNonFormatChar: the first UTF-16 unit of src that is not a format character (Cf), else defChar.
    private static wchar findNonFormatChar(string src, wchar defChar) pure nothrow @nogc
    {
        size_t index;
        while (index < src.length)
        {
            wchar[2] units;
            const count = nextUnits(src, index, units);
            foreach (unit; units[0 .. count])
                if (!isFormat(unit))
                    return unit;
        }
        return defChar;
    }

    // Java's String.charAt(0): the first UTF-16 unit.
    private static wchar charAt0(string text) pure nothrow @nogc
    {
        size_t index;
        wchar[2] units;
        return nextUnits(text, index, units) ? units[0] : wchar.init;
    }

    // Decodes the code point at src[index] (advancing index) into one or two UTF-16 units.
    private static size_t nextUnits(string src, ref size_t index, ref wchar[2] units) pure nothrow @nogc
    {
        if (index >= src.length)
            return 0;
        const lead = src[index];
        const width = lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4;
        static immutable ubyte[5] leadMask = [0, 0x7F, 0x1F, 0x0F, 0x07];
        dchar c = lead & leadMask[width];
        foreach (i; 1 .. width)
            c = (c << 6) | (index + i < src.length ? src[index + i] & 0x3F : 0);
        index += width;
        if (c < 0x10000)
        {
            units[0] = cast(wchar) c;
            return 1;
        }
        units[0] = cast(wchar)(0xD800 + ((c - 0x10000) >> 10));
        units[1] = cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF));
        return 2;
    }

    // Character.getType(c) == Character.FORMAT for a UTF-16 unit, from Java 21's Unicode 15 data: the BMP's Cf
    // ranges, as (first, last) pairs.
    private static bool isFormat(wchar c) pure nothrow @nogc
    {
        static immutable wchar[2][14] ranges = [
            [0x00AD, 0x00AD], [0x0600, 0x0605], [0x061C, 0x061C], [0x06DD, 0x06DD], [0x070F,
                0x070F], [0x0890, 0x0891], [0x08E2, 0x08E2], [0x180E, 0x180E], [0x200B, 0x200F],
            [0x202A, 0x202E], [0x2060, 0x2064], [0x2066, 0x206F], [0xFEFF, 0xFEFF], [0xFFF9, 0xFFFB]
        ];
        foreach (range; ranges)
            if (c >= range[0] && c <= range[1])
                return true;
        return false;
    }

    // Character.toString(c): a lone surrogate has no UTF-8 form and becomes U+FFFD.
    private static string text(wchar c) pure nothrow
    {
        import flint.java.text.internal.decimalformatsymbols : encodeSymbol;

        if (c >= 0xD800 && c <= 0xDFFF)
            return "�";
        char[3] buffer;
        const width = encodeSymbol(c, buffer);
        return buffer[0 .. width].idup;
    }
}
