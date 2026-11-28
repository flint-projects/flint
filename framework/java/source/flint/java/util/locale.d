/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.locale;

import flint.engine.aot.any : Any;
import flint.engine.aot.descriptor : TypeKind;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals, statelessInstance;
import flint.java.lang : ClassCastException, IllegalArgumentException, IllegalStateException, IndexOutOfBoundsException, Iterable, NullPointerException, RuntimeException, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import std.typecons : Nullable;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.stream : Stream;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
import flint.java.util.objects : Objects;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.rawmap : RawMap;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.collection : Collection;
import flint.java.util.list : List;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ArrayList, EmptyList, ImmutableList, UnmodifiableListIterator, isErasedListElement, isErasedElement, isListInterface, ErasedList, ErasedArrayList, ErasedUnmodifiableList, checkIndex;
import flint.java.util.hashset : HashSet, ErasedHashSet;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Locale

/++
Java's `Locale` (clean room, from the Java SE specification): a language, a country (region), a variant and a script,
normalized as Java does (the language lowercase, the country uppercase, and the script title case). Like flint.java's `Charset`, it is a
value type, so its constants are `static immutable`. `forLanguageTag` stores scripts and extensions and restores
legacy variants from `x-lvariant` private use. `getDefault` reads the POSIX locale
(`LC_ALL`, then `LANG`) once per call; `setDefault` is not provided, because framework modules keep no mutable
module state.
+/
struct Locale
{
    /// Selects the default locale for display or formatting.
    enum Category
    {
        DISPLAY, /// Locale for displaying names and user-facing labels.
        FORMAT, /// Locale for formatting dates, numbers, and currencies.
    }

    /// Singleton identifying a private-use extension.
    enum wchar PRIVATE_USE_EXTENSION = 'x';

    /// Singleton identifying a Unicode locale extension.
    enum wchar UNICODE_LOCALE_EXTENSION = 'u';

    private string language;
    private string country;
    private string variant;
    private string script;
    private string extensions;

    /// A locale for `language`, `country` and `variant`.
    this(string language, string country = "", string variant = "") pure nothrow
    {
        this.language = asciiCase(language, false);
        if (this.language == "iw")
            this.language = "he";
        else if (this.language == "ji")
            this.language = "yi";
        else if (this.language == "in")
            this.language = "id";
        this.country = asciiCase(country, true);
        this.variant = variant;
        addCompatibilityExtensions();
    }

    /// The locale with the specified language.
    static Locale of(string language) pure nothrow
    {
        return Locale(language);
    }

    /// The locale with the specified language and country.
    static Locale of(string language, string country) pure nothrow
    {
        return Locale(language, country);
    }

    /// The locale with the specified language, country and variant.
    static Locale of(string language, string country, string variant) pure nothrow
    {
        return Locale(language, country, variant);
    }

    /// A value copy of this locale.
    Locale clone() const pure nothrow @nogc
    {
        return this;
    }

    static immutable Locale ROOT = Locale(""); ///
    static immutable Locale ENGLISH = Locale("en"); ///
    static immutable Locale FRENCH = Locale("fr"); ///
    static immutable Locale GERMAN = Locale("de"); ///
    static immutable Locale ITALIAN = Locale("it"); ///
    static immutable Locale JAPANESE = Locale("ja"); ///
    static immutable Locale CHINESE = Locale("zh"); ///
    static immutable Locale US = Locale("en", "US"); ///
    static immutable Locale UK = Locale("en", "GB"); ///
    static immutable Locale CANADA = Locale("en", "CA"); ///
    static immutable Locale FRANCE = Locale("fr", "FR"); ///
    static immutable Locale GERMANY = Locale("de", "DE"); ///
    static immutable Locale ITALY = Locale("it", "IT"); ///
    static immutable Locale JAPAN = Locale("ja", "JP"); ///
    static immutable Locale KOREAN = Locale("ko"); ///
    static immutable Locale KOREA = Locale("ko", "KR"); ///
    static immutable Locale CANADA_FRENCH = Locale("fr", "CA"); ///
    static immutable Locale SIMPLIFIED_CHINESE = Locale("zh", "CN"); ///
    static immutable Locale TRADITIONAL_CHINESE = Locale("zh", "TW"); ///
    static immutable Locale CHINA = SIMPLIFIED_CHINESE; ///
    static immutable Locale PRC = SIMPLIFIED_CHINESE; ///
    static immutable Locale TAIWAN = TRADITIONAL_CHINESE; ///

    /// The language code, lower case; empty when absent.
    string getLanguage() const pure nothrow @nogc
    {
        return language;
    }

    /// The country (region) code, upper case; empty when absent.
    string getCountry() const pure nothrow @nogc
    {
        return country;
    }

    /// The variant; empty when absent.
    string getVariant() const pure nothrow @nogc
    {
        return variant;
    }

    /// The four-letter script in title case, or empty when absent.
    string getScript() const pure nothrow @nogc
    {
        return script;
    }

    /// Whether an extension is present.
    bool hasExtensions() const pure nothrow @nogc
    {
        return extensions.length != 0;
    }

    /// Remove extensions while retaining the language, country, script and variant.
    Locale stripExtensions() const pure nothrow @nogc
    {
        Locale result = this;
        result.extensions = null;
        return result;
    }

    /// The extension payload for an ASCII letter singleton, or absent.
    Nullable!string getExtension()(wchar key) const
    {
        const lower = key | 0x20;
        if (lower < 'a' || lower > 'z')
        {
            import flint.engine.aot.text : utf8;

            const displayed = utf8(key);
            const text = displayed is null ? "\uFFFD" : displayed;
            throw new IllegalArgumentException("Ill-formed extension key: " ~ text);
        }
        const payload = extensionPayload(cast(char) lower);
        return payload.length ? Nullable!string(payload) : Nullable!string.init;
    }

    /// The unmodifiable set of canonical extension singleton keys.
    Set!wchar getExtensionKeys()() const
    {
        wchar[] keys;
        for (size_t start; start < extensions.length; start = extensionEnd(start) + 1)
            keys ~= cast(wchar) extensions[start];
        return Set!wchar.of(keys);
    }

    /// The unmodifiable set of canonical Unicode attributes.
    Set!string getUnicodeLocaleAttributes()() const
    {
        return unicodeLocaleItems(false);
    }

    /// The unmodifiable set of canonical Unicode keys, including typeless keys.
    Set!string getUnicodeLocaleKeys()() const
    {
        return unicodeLocaleItems(true);
    }

    private Set!string unicodeLocaleItems()(bool keywords) const
    {
        string[] items;
        string remaining = extensionPayload(cast(char) UNICODE_LOCALE_EXTENSION);
        while (remaining.length)
        {
            const part = takeTagSubtag(remaining);
            const keyword = part.length == 2;
            if (keyword && !keywords)
                break;
            if (keyword == keywords)
                items ~= part;
        }
        return Set!string.of(items);
    }

    /// The type of a two-character Unicode key. A present typeless key has an empty value.
    Nullable!string getUnicodeLocaleType()(string key) const
    {
        if (key.length != 2 || !isAsciiAlphanumeric(key))
            throw new IllegalArgumentException("Ill-formed Unicode locale key: " ~ key);
        string remaining = extensionPayload(cast(char) UNICODE_LOCALE_EXTENSION);
        while (remaining.length)
        {
            const part = takeTagSubtag(remaining);
            if (part.length == 2 && matchesLowercaseTag(key, part))
                return Nullable!string(unicodeKeywordType(remaining));
        }
        return Nullable!string.init;
    }

    private string extensionPayload(char key) const pure nothrow @nogc
    {
        size_t start;
        while (start < extensions.length)
        {
            const singleton = extensions[start];
            const end = extensionEnd(start);
            if (singleton == key)
                return extensions[start + 2 .. end];
            start = end + 1;
        }
        return null;
    }

    private size_t extensionEnd(size_t start) const pure nothrow @nogc
    {
        if (extensions[start] != PRIVATE_USE_EXTENSION)
            for (size_t i = start + 2; i + 2 < extensions.length; ++i)
                if (extensions[i] == '-' && extensions[i + 2] == '-')
                    return i;
        return extensions.length;
    }

    private static string takeTagSubtag(ref string remaining) pure nothrow @nogc
    {
        size_t end;
        while (end < remaining.length && remaining[end] != '-')
            ++end;
        const part = remaining[0 .. end];
        remaining = end == remaining.length ? null : remaining[end + 1 .. $];
        return part;
    }

    private static string unicodeKeywordType(string remaining) pure nothrow @nogc
    {
        const payload = remaining;
        size_t length;
        while (remaining.length)
        {
            const part = takeTagSubtag(remaining);
            if (part.length == 2)
                break;
            length += part.length + (length ? 1 : 0);
        }
        return payload[0 .. length];
    }

    /// Equal language, country, variant, script and extensions.
    bool equals(const Locale other) const pure nothrow @nogc
    {
        return opEquals(other);
    }

    /// Equal language, country, variant, script and extensions.
    bool opEquals(const Locale other) const pure nothrow @nogc
    {
        return language == other.language && country == other.country && variant == other.variant
            && script == other.script && extensions == other.extensions;
    }

    /// The hash used by D associative arrays.
    size_t toHash() const pure nothrow
    {
        const base = hashOf(variant, hashOf(country, hashOf(language)));
        const scriptHash = script.length ? hashOf(script, base) : base;
        return extensions.length ? hashOf(extensions, scriptHash) : scriptHash;
    }

    /// Java's `hashCode` over the base fields and the canonical extension ID.
    int hashCode() const pure nothrow @nogc
    {
        import flint.java.lang : stringHashCode;

        int hash = stringHashCode(language);
        hash = 31 * hash + stringHashCode(script);
        hash = 31 * hash + stringHashCode(country);
        hash = 31 * hash + stringHashCode(variant);
        return hash ^ stringHashCode(extensions);
    }

    /// `language_COUNTRY_variant`, with an empty result when both language and country are absent.
    string toString() const pure nothrow
    {
        if (!country.length && (!language.length || (!variant.length && !script.length && !extensions.length)))
            return language;
        string result = language ~ "_" ~ country;
        if (variant.length)
            result ~= "_" ~ variant;
        if (script.length)
            result ~= "_#" ~ script;
        if (extensions.length)
            result ~= (script.length ? "_" : "_#") ~ extensions;
        return result;
    }

    /// The BCP 47 tag for the language, region and variant.
    string toLanguageTag() const pure nothrow
    {
        if (language == "no" && country == "NO" && variant == "NY")
            return appendLocaleExtensions(script.length ? "nn-" ~ script ~ "-NO" : "nn-NO");

        string tag = isAlpha(language, 2, 8) ? language : null;
        if (script.length)
            tag = tag.length ? tag ~ "-" ~ script : "und-" ~ script;
        if (isAlpha(country, 2, 2) || isDigits(country, 3))
            tag = tag.length ? tag ~ "-" ~ country : "und-" ~ country;

        tag = appendTagVariants(tag);
        return tag.length ? tag : "und";
    }

    private string appendTagVariants(string tag) const pure nothrow
    {
        bool privateUse;
        for (size_t start; start < variant.length;)
        {
            size_t end = start;
            while (end < variant.length && variant[end] != '_')
                ++end;
            const subtag = variant[start .. end];
            if (!privateUse && isVariant(subtag))
                tag = tag.length ? tag ~ "-" ~ subtag : "und-" ~ subtag;
            else
            {
                if (!subtag.length || subtag.length > 8 || !isAsciiAlphanumeric(subtag))
                    break;
                if (!privateUse)
                {
                    tag = startLegacyVariantSuffix(tag);
                    privateUse = true;
                }
                tag ~= "-" ~ subtag;
            }
            start = end + 1;
        }
        return privateUse ? tag : appendLocaleExtensions(tag);
    }

    private string appendLocaleExtensions(string tag) const pure nothrow
    {
        if (!extensions.length)
            return tag;
        if (tag.length)
            return tag ~ "-" ~ extensions;
        return extensions[0] == PRIVATE_USE_EXTENSION ? extensions : "und-" ~ extensions;
    }

    private string startLegacyVariantSuffix(string tag) const pure nothrow
    {
        tag = appendLocaleExtensions(tag);
        if (extensionPayload(cast(char) PRIVATE_USE_EXTENSION).length)
            return tag ~ "-lvariant";
        return tag.length ? tag ~ "-x-lvariant" : "x-lvariant";
    }

    /// The locale of a BCP 47 tag (`en-US`, `de`, `und`, `zh-Hant-TW`); an ill-formed subtag ends the parse.
    static Locale forLanguageTag(string languageTag) pure nothrow
    {
        languageTag = replaceGrandfatheredTag(languageTag);
        string[] subtags;
        size_t start;
        foreach (i; 0 .. languageTag.length + 1)
            if (i == languageTag.length || languageTag[i] == '-')
            {
                subtags ~= languageTag[start .. i];
                start = i + 1;
            }
        string lang, region, parsedScript;
        size_t next;
        if (subtags.length && isAlpha(subtags[0], 2, 8))
        {
            lang = subtags[0] == "und" ? "" : subtags[0];
            next = 1;
            while (next < subtags.length && next <= 3 && isAlpha(subtags[next], 3, 3))
            {
                if (next == 1)
                    lang = subtags[next];
                ++next;
            }
        }
        else if (!subtags.length || !isPrivateUseSingleton(subtags[0]))
            return Locale.init;
        if (next < subtags.length && isAlpha(subtags[next], 4, 4))
            parsedScript = canonicalScript(subtags[next++]);
        if (next < subtags.length && (isAlpha(subtags[next], 2, 2) || isDigits(subtags[next], 3)))
            region = subtags[next++];
        Locale locale = Locale(lang, region);
        locale.script = parsedScript;
        parseTagSuffix(subtags[next .. $], locale);
        locale.addCompatibilityExtensions();
        return locale;
    }

    private void addCompatibilityExtensions() pure nothrow @nogc
    {
        if (script.length || extensions.length)
            return;
        if (language == "ja" && country == "JP" && variant == "JP")
            extensions = "u-ca-japanese";
        else if (language == "th" && country == "TH" && variant == "TH")
            extensions = "u-nu-thai";
    }

    private static string canonicalScript(string subtag) pure nothrow
    {
        char[4] normalized;
        normalized[0] = cast(char)(subtag[0] & 0xDF);
        foreach (i; 1 .. normalized.length)
            normalized[i] = cast(char)(subtag[i] | 0x20);
        return subtag == normalized[] ? subtag : normalized[].idup;
    }

    private static string replaceGrandfatheredTag(string tag) pure nothrow @nogc
    {
        if (tag.length < 5 || tag.length > 11 || (tag.length == 5 && tag[1] != '-'))
            return tag;

        struct Replacement
        {
            string original;
            string replacement;
        }

        // Java SE 21 grandfathered tags, including replacements carrying private use.
        static immutable Replacement[] replacements = [
            Replacement("art-lojban", "jbo"), Replacement("cel-gaulish", "xtg-x-cel-gaulish"),
            Replacement("en-gb-oed", "en-GB-x-oed"), Replacement("i-ami", "ami"),
            Replacement("i-bnn", "bnn"), Replacement("i-default", "en-x-i-default"),
            Replacement("i-enochian", "und-x-i-enochian"), Replacement("i-hak", "hak"),
            Replacement("i-klingon", "tlh"), Replacement("i-lux", "lb"),
            Replacement("i-mingo", "see-x-i-mingo"), Replacement("i-navajo", "nv"),
            Replacement("i-pwn", "pwn"), Replacement("i-tao", "tao"), Replacement("i-tay",
                    "tay"), Replacement("i-tsu", "tsu"), Replacement("no-bok", "nb"),
            Replacement("no-nyn", "nn"), Replacement("sgn-be-fr", "sfb"),
            Replacement("sgn-be-nl", "vgt"), Replacement("sgn-ch-de", "sgg"),
            Replacement("zh-guoyu", "cmn"), Replacement("zh-hakka", "hak"),
            Replacement("zh-min", "nan-x-zh-min"), Replacement("zh-min-nan", "nan"),
            Replacement("zh-xiang", "hsn"),
        ];
        foreach (entry; replacements)
            if (matchesLowercaseTag(tag, entry.original))
                return entry.replacement;
        return tag;
    }

    private static void parseTagSuffix(string[] subtags, ref Locale locale) pure nothrow
    {
        size_t next;
        while (next < subtags.length && isVariant(subtags[next]))
            ++next;
        string[] legacyVariants;
        if (next < subtags.length && isAlpha(subtags[next], 1, 1))
            locale.extensions = parseExtensions(subtags[next .. $], legacyVariants);
        string[][2] variants = [subtags[0 .. next], legacyVariants];

        string first;
        char[] joined;
        foreach (group; variants)
            foreach (subtag; group)
            {
                if (!first.length)
                    first = subtag;
                else
                {
                    if (!joined.length)
                        joined = first.dup;
                    joined ~= '_';
                    joined ~= subtag;
                }
            }
        locale.variant = joined.length ? joined.idup : first;
    }

    private static string parseExtensions(string[] subtags, out string[] legacyVariants) pure nothrow
    {
        string[26] payloads;
        size_t next;
        while (next < subtags.length && isAlpha(subtags[next], 1, 1) && !isPrivateUseSingleton(subtags[next]))
        {
            const key = subtags[next][0] | 0x20;
            const first = ++next;
            while (next < subtags.length && isTagPayload(subtags[next], 2))
                ++next;
            if (next == first)
                return renderExtensions(payloads);
            if (!payloads[key - 'a'].length)
            {
                const parts = subtags[first .. next];
                payloads[key - 'a'] = key == UNICODE_LOCALE_EXTENSION ? canonicalUnicodePayload(parts) : tagPayload(
                        parts);
            }
        }
        if (next < subtags.length && isPrivateUseSingleton(subtags[next]))
            payloads[PRIVATE_USE_EXTENSION - 'a'] = privateTagPayload(subtags[next + 1 .. $], legacyVariants);
        return renderExtensions(payloads);
    }

    private static string privateTagPayload(string[] subtags, out string[] legacyVariants) pure nothrow
    {
        size_t end;
        while (end < subtags.length && isTagPayload(subtags[end], 1))
            ++end;
        foreach (i; 0 .. end)
            if (i + 1 < end && matchesLowercaseTag(subtags[i], "lvariant"))
            {
                legacyVariants = subtags[i + 1 .. end];
                return tagPayload(subtags[0 .. i]);
            }
        return tagPayload(subtags[0 .. end]);
    }

    private static string renderExtensions(ref const string[26] payloads) pure nothrow
    {
        string result;
        foreach (i, payload; payloads)
        {
            if (!payload.length || i == PRIVATE_USE_EXTENSION - 'a')
                continue;
            result = appendSingleton(result, cast(char)('a' + i), payload);
        }
        const privateUse = payloads[PRIVATE_USE_EXTENSION - 'a'];
        if (privateUse.length)
            result = appendSingleton(result, cast(char) PRIVATE_USE_EXTENSION, privateUse);
        return result;
    }

    private static string appendSingleton(string tag, char singleton, string payload) pure nothrow
    {
        if (tag.length)
            tag ~= '-';
        return tag ~ singleton ~ '-' ~ payload;
    }

    private static string canonicalUnicodePayload(const string[] subtags) pure nothrow
    {
        string[] attributes;
        string[] keywords;
        size_t next;
        while (next < subtags.length && subtags[next].length != 2)
            insertUnicodeItem(attributes, asciiCase(subtags[next++], false), false);
        while (next < subtags.length)
        {
            const key = asciiCase(subtags[next++], false);
            const first = next;
            while (next < subtags.length && subtags[next].length != 2)
                ++next;
            const type = tagPayload(subtags[first .. next]);
            insertUnicodeItem(keywords, type.length ? key ~ "-" ~ type : key, true);
        }

        const attributesTag = tagPayload(attributes);
        const keywordsTag = tagPayload(keywords);
        return attributesTag.length && keywordsTag.length ? attributesTag ~ "-" ~ keywordsTag
            : attributesTag ~ keywordsTag;
    }

    private static void insertUnicodeItem(ref string[] items, string item, bool keyword) pure nothrow
    {
        const identity = keyword ? item[0 .. 2] : item;
        size_t position;
        while (position < items.length)
        {
            const existing = keyword ? items[position][0 .. 2] : items[position];
            if (existing == identity)
                return;
            if (existing > identity)
                break;
            ++position;
        }
        const last = items.length;
        items ~= item;
        for (size_t i = last; i > position; --i)
            items[i] = items[i - 1];
        items[position] = item;
    }

    private static string tagPayload(const string[] subtags) pure nothrow
    {
        string result;
        foreach (subtag; subtags)
        {
            if (result.length)
                result ~= '-';
            result ~= asciiCase(subtag, false);
        }
        return result;
    }

    private static bool isPrivateUseSingleton(string subtag) pure nothrow @nogc
    {
        return subtag.length == 1 && (subtag[0] | 0x20) == PRIVATE_USE_EXTENSION;
    }

    private static bool isTagPayload(string subtag, size_t minLength) pure nothrow @nogc
    {
        return subtag.length >= minLength && subtag.length <= 8 && isAsciiAlphanumeric(subtag);
    }

    private static bool matchesLowercaseTag(string tag, string lower) pure nothrow @nogc
    {
        if (tag.length != lower.length)
            return false;
        foreach (i, ch; tag)
        {
            const folded = (ch >= 'A' && ch <= 'Z') ? ch + ('a' - 'A') : ch;
            if (folded != lower[i])
                return false;
        }
        return true;
    }

    /// The default locale: the POSIX locale of `LC_ALL`, else `LANG` (`en_US.UTF-8` gives en-US); `C`, `POSIX` or
    /// none gives `en_US`, as the JDK does.
    static Locale getDefault()
    {
        import flint.engine.aot.host : environmentVariable;

        string posix = environmentVariable("LC_ALL", "");
        if (!posix.length)
            posix = environmentVariable("LANG", "");
        return fromPosix(posix);
    }

    /// The locale of a POSIX locale name: `language_COUNTRY.charset@modifier`.
    static Locale fromPosix(string name) pure nothrow
    {
        size_t end = name.length;
        foreach (i, c; name)
            if (c == '.' || c == '@')
            {
                end = i;
                break;
            }
        const base = name[0 .. end];
        if (!base.length || base == "C" || base == "POSIX")
            return Locale("en", "US");
        foreach (i, c; base)
            if (c == '_')
                return Locale(base[0 .. i], base[i + 1 .. $]);
        return Locale(base);
    }

    private static string asciiCase(string text, bool upper) pure nothrow
    {
        foreach (i, c; text)
            if (upper ? (c >= 'a' && c <= 'z') : (c >= 'A' && c <= 'Z'))
            {
                char[] result = text.dup;
                foreach (ref r; result[i .. $])
                    if (upper && r >= 'a' && r <= 'z')
                        r -= 32;
                    else if (!upper && r >= 'A' && r <= 'Z')
                        r += 32;
                return result.idup;
            }
        return text;
    }

    private static bool isAlpha(string s, size_t min, size_t max) pure nothrow @nogc
    {
        if (s.length < min || s.length > max)
            return false;
        foreach (c; s)
            if (!((c | 0x20) >= 'a' && (c | 0x20) <= 'z'))
                return false;
        return true;
    }

    private static bool isDigits(string s, size_t length) pure nothrow @nogc
    {
        if (s.length != length)
            return false;
        foreach (c; s)
            if (c < '0' || c > '9')
                return false;
        return true;
    }

    private static bool isVariant(string s) pure nothrow @nogc
    {
        const digitLed = s.length == 4 && s[0] >= '0' && s[0] <= '9';
        return (digitLed || (s.length >= 5 && s.length <= 8)) && isAsciiAlphanumeric(s);
    }

    private static bool isAsciiAlphanumeric(string s) pure nothrow @nogc
    {
        foreach (c; s)
            if (!((c >= '0' && c <= '9') || ((c | 0x20) >= 'a' && (c | 0x20) <= 'z')))
                return false;
        return true;
    }
}
