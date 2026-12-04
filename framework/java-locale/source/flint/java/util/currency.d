// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.util.Currency` (ported from OpenJDK 21.0.13's `java/util/Currency.java`, Modified by the Flint authors): an
ISO 4217 currency, over the locale provider engine's currency table (Java's currency data) and CLDR symbol and
display-name bundles.

Like `Locale`, it is an immutable value (R11): Java keeps one instance per code, so equality by code is identity.
Symbols cover java.base's root and English data, and every CLDR locale once the complete locale set is registered
(D-JDK-12); display names cover root and English, and with the complete set another display locale throws
`UnsupportedOperationException` (D-JDK-11) instead of answering in the wrong language.
+/
module flint.java.util.currency;

import flint.java.util.locale : Locale;
import flint.java.util.internal.locale.provider : LocaleId, LookupStatus, currencyDisplayName,
    currencySymbol, regionOverride;
import std.typecons : Nullable;

@safe:

/// Java's `Currency`.
struct Currency
{
    private ushort index = ushort.max;

    private this(ushort index) pure nothrow @nogc
    {
        this.index = index;
    }

    /// The currency of an ISO 4217 code. Throws `IllegalArgumentException` for any other code.
    static Currency getInstance(string currencyCode)
    {
        const found = find(currencyCode);
        if (found < 0)
        {
            import flint.java.lang.illegalargumentexception : IllegalArgumentException;

            if (currencyCode.length != 3)
                throw new IllegalArgumentException(
                        "The input currency code: \"" ~ currencyCode ~ "\" must have a length of 3 characters");
            throw new IllegalArgumentException(
                    "The input currency code: \"" ~ currencyCode ~ "\" is not a valid ISO 4217 code");
        }
        return Currency(cast(ushort) found);
    }

    /++
    The currency of `locale`'s country, after its Unicode `cu` (currency) and `rg` (region) overrides; null for a
    country without a currency, such as Antarctica. Throws `IllegalArgumentException` when the country is not an
    ISO 3166 code.
    +/
    static Nullable!Currency getInstance(const Locale locale)
    {
        const cu = locale.getUnicodeLocaleType("cu");
        if (!cu.isNull)
        {
            char[3] upper;
            if (cu.get.length == 3)
            {
                foreach (i, c; cu.get)
                    upper[i] = c >= 'a' && c <= 'z' ? cast(char)(c & ~0x20) : c;
                const found = find(upper[]);
                if (found >= 0)
                    return Nullable!Currency(Currency(cast(ushort) found));
            }
        }
        char[2] buffer;
        const rg = locale.getUnicodeLocaleType("rg");
        const(char)[] country = rg.isNull ? null : regionOverride(rg.get, buffer);
        if (country is null)
            country = locale.getCountry();
        const region = regionIndex(country);
        if (region < 0)
        {
            import flint.java.lang.illegalargumentexception : IllegalArgumentException;

            throw new IllegalArgumentException("The country of the input locale: \"" ~ locale.toString()
                    ~ "\" is not a valid ISO 3166 country code");
        }
        import flint.java.util.internal.locale.data.currencies : regionCurrencies;

        const currency = regionCurrencies[region];
        return currency == 0xFFFF ? Nullable!Currency.init : Nullable!Currency(Currency(currency));
    }

    /// Every currency, sorted by code (Java returns a mutable `Set`; R10 gives an array).
    static Currency[] getAvailableCurrencies() pure nothrow
    {
        import flint.java.util.internal.locale.data.currencies : numbers;

        auto result = new Currency[numbers.length];
        foreach (i, ref currency; result)
            currency = Currency(cast(ushort) i);
        return result;
    }

    /// The ISO 4217 code.
    string getCurrencyCode() const pure nothrow @nogc
    {
        import flint.java.util.internal.locale.data.currencies : codes;

        return codes[3 * index .. 3 * index + 3];
    }

    /// The symbol in the default locale (D-JDK-11: `Locale.getDefault()`, not the DISPLAY category default).
    string getSymbol() const
    {
        return getSymbol(Locale.getDefault());
    }

    /// The symbol in `locale`, after its `rg` override; the code when no CLDR bundle of the locale names one.
    string getSymbol(const Locale locale) const
    {
        char[2] buffer;
        const rg = locale.getUnicodeLocaleType("rg");
        const region = rg.isNull ? null : regionOverride(rg.get, buffer);
        scope id = LocaleId.of(locale);
        if (region !is null)
            id.region = region;
        return symbolIn(id);
    }

    /// The symbol for an engine locale identity (Java's `getSymbol` after its region override).
    string symbolIn(scope const LocaleId id) const nothrow @nogc
    {
        const symbol = currencySymbol(id, getCurrencyCode());
        return symbol.found ? symbol.text : getCurrencyCode();
    }

    /// The default number of fraction digits, or -1 for pseudo-currencies such as XAU.
    int getDefaultFractionDigits() const pure nothrow @nogc
    {
        import flint.java.util.internal.locale.data.currencies : numbers;

        const digits = numbers[index] & 0xFF;
        return digits == 0xFF ? -1 : digits;
    }

    /// The ISO 4217 numeric code.
    int getNumericCode() const pure nothrow @nogc
    {
        import flint.java.util.internal.locale.data.currencies : numbers;

        return numbers[index] >> 8;
    }

    /// The numeric code as three digits, zero padded.
    string getNumericCodeAsString() const pure nothrow
    {
        const code = getNumericCode();
        immutable char[3] text = [
            cast(char)('0' + code / 100 % 10), cast(char)('0' + code / 10 % 10),
            cast(char)('0' + code % 10)
        ];
        return text[].idup;
    }

    /// The display name in the default locale (D-JDK-11).
    string getDisplayName() const
    {
        return getDisplayName(Locale.getDefault());
    }

    /// The display name in `locale`; the code when no bundle names it. Throws `UnsupportedOperationException` for a
    /// display locale whose names Flint does not keep (only root and English).
    string getDisplayName(const Locale locale) const
    {
        const name = currencyDisplayName(LocaleId.of(locale), getCurrencyCode());
        if (name.status == LookupStatus.unsupported)
        {
            import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

            throw new UnsupportedOperationException(
                    "Currency display names in " ~ locale.toString() ~ " are not kept (root and English only)");
        }
        return name.found ? name.text : getCurrencyCode();
    }

    /// The ISO 4217 code.
    string toString() const pure nothrow @nogc
    {
        return getCurrencyCode();
    }

    /// Java's `hashCode` (identity in Java; here the code's index).
    int hashCode() const pure nothrow @nogc
    {
        return index;
    }

    /// The index of a code in the currency table, or -1.
    private static ptrdiff_t find(scope const(char)[] code) pure nothrow @nogc
    {
        import flint.java.util.internal.locale.data.currencies : codes;

        if (code.length != 3)
            return -1;
        size_t low;
        size_t high = codes.length / 3;
        while (low < high)
        {
            const middle = (low + high) / 2;
            const name = codes[3 * middle .. 3 * middle + 3];
            if (name < code)
                low = middle + 1;
            else if (name > code)
                high = middle;
            else
                return middle;
        }
        return -1;
    }

    /// The index of a two-letter region (either case) in the region table, or -1.
    private static ptrdiff_t regionIndex(scope const(char)[] region) pure nothrow @nogc
    {
        import flint.java.util.internal.locale.data.currencies : regions;

        if (region.length != 2)
            return -1;
        char[2] upper;
        foreach (i, c; region)
        {
            const letter = c & ~0x20;
            if (letter < 'A' || letter > 'Z')
                return -1;
            upper[i] = cast(char) letter;
        }
        size_t low;
        size_t high = regions.length / 2;
        while (low < high)
        {
            const middle = (low + high) / 2;
            const name = regions[2 * middle .. 2 * middle + 2];
            if (name < upper[])
                low = middle + 1;
            else if (name > upper[])
                high = middle;
            else
                return middle;
        }
        return -1;
    }
}
