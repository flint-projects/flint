// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The locale provider engine (docs/spring/phase2/jdk-engines.md, "Locale services"): what Java 21's
`LocaleProviderAdapter`, `LocaleServiceProviderPool`, `LocaleResources` and `ResourceBundle` give the `java.text`
and `java.util` bodies, over the bundle stores generated from Temurin in `flint.java.util.internal.locale.data`.

Locale data is opt-in at composition (D-JDK-12): until the composition root registers a data set
(`flint.java.locale.all.registerAllLocales()`, or a language's partition from `flint.java.locale.languages`), the
engine answers as a Java runtime without the jdk.localedata module, from java.base's root and English bundles, and
links nothing else. A partition answers for its languages' locales only; every other locale keeps that answer.

Java's default providers are CLDR, then COMPAT (the JRE adapter). With the complete set the engine models both:
- The `java.text` format services (`DecimalFormatSymbols`, `NumberFormat`, `DateFormatSymbols`, `DateFormat`) use
  one adapter, chosen by `LocaleProviderAdapter.getAdapter`: the first that supports the locale, else one that
  supports a candidate of it. That is CLDR, except for a locale only COMPAT lists (sr-BA, zh-SG, ja_JP_JP) or one
  whose `toString()` is empty (und-Latn).
- The name services (`Currency.getSymbol`, `getDisplayName`, `Locale.getDisplay*`) go through
  `LocaleServiceProviderPool`: at each candidate of the locale, each adapter that supports it answers from its own
  bundle chain, CLDR first.
- A CLDR chain is CLDR's language aliases, the candidates of `ResourceBundle.Control` (its Norwegian and Chinese
  cases), CLDR's irregular parents, then the first candidate that has a bundle and that bundle's parent links. A
  COMPAT chain is every candidate that has a bundle, in order.

Rule 4 of jdk-port.md: each function names only the stores it reads, so a program links only the tables it uses,
and the root and English number data and dollar sign never reach a table. Every function is `nothrow @nogc` and
allocates nothing: results are slices of the immutable tables.

A category whose store keeps only root and English (dates, display names, currency names) reports `unsupported`
when the chain reaches a bundle Java has and the store omits, instead of answering from root.
+/
module flint.java.util.internal.locale.provider;

import flint.conc.slot : ProcessSlot;
import flint.java.util.internal.locale.data.layout : AvailableLocales, BundleIndex, BundleStore,
    LocaleTables, TagSet, rootBundle;

@safe:

private alias Text = const(char)[];
private alias Tables = immutable(LocaleTables)*;
private alias Store = immutable(BundleStore)*;
private alias Index = immutable(BundleIndex);

/// The parts of a `java.util.Locale` a lookup depends on. Build it with `LocaleId.of`; set `region` for a Unicode
/// `rg` override (`CalendarDataUtility.findRegionOverride`).
struct LocaleId
{
    const(char)[] language; /// Lower case, as `Locale.getLanguage`.
    const(char)[] script; /// Title case, as `Locale.getScript`.
    const(char)[] region; /// Upper case, as `Locale.getCountry`.
    const(char)[] variant; /// As `Locale.getVariant`.
    bool extensions; /// `Locale.hasExtensions`.

    /// The identity of `locale`.
    static LocaleId of(L)(ref const L locale) pure nothrow @nogc
    {
        return LocaleId(locale.getLanguage(), locale.getScript(), locale.getCountry(),
                locale.getVariant(), locale.hasExtensions());
    }
}

/// Whether a lookup found a value.
enum LookupStatus : ubyte
{
    found, /// The chain defines the key.
    missing, /// No bundle of the chain defines it (Java's `MissingResourceException`, or `containsKey` false).
    unsupported, /// The chain reaches a bundle Java has and Flint does not keep (only root and English).
}

/// A found value: one string, or a string array, as slices of an immutable store.
struct LocaleStrings
{
    private immutable(BundleStore)* store;
    private uint first;
    private uint count;
    LookupStatus status = LookupStatus.missing; ///
    private immutable(string)[] direct; // a fast path's constant, which needs no table
    private string self; // a value equal to its key

    private static LocaleStrings constant(immutable(string)[] value) pure nothrow @nogc
    {
        LocaleStrings result;
        result.direct = value;
        result.count = cast(uint) value.length;
        result.status = LookupStatus.found;
        return result;
    }

    private static LocaleStrings of(LookupStatus status) pure nothrow @nogc
    {
        LocaleStrings result;
        result.status = status;
        return result;
    }

    /// Whether the lookup found a value.
    bool found() const pure nothrow @nogc
    {
        return status == LookupStatus.found;
    }

    /// The number of strings: 1 for a string value.
    size_t length() const pure nothrow @nogc
    {
        return count;
    }

    /// The `index`th string.
    string opIndex(size_t index) const pure nothrow @nogc
    in (index < count)
    {
        if (direct !is null)
            return direct[index];
        if (self !is null)
            return self;
        return pooled(store.valuePool, store.valueRefs[first + index]);
    }

    /// The value of a string key (the first string of an array).
    string text() const pure nothrow @nogc
    {
        return count ? this[0] : null;
    }
}

/// The bundle chain of one category for one locale: the bundles a lookup reads, most specific first.
struct BundleRef
{
    private immutable(BundleStore)* store;
    private immutable(BundleIndex)* index;
    private ushort[maxChain] chain;
    private ubyte length;
    private bool omittedTail; // the chain goes on to a bundle the store omits
    LookupStatus status = LookupStatus.missing; /// `found` when the chain has a bundle.

    /// The value of `key` in the first bundle of the chain that defines it.
    LocaleStrings get(scope const(char)[] key) const pure nothrow @nogc
    {
        if (status != LookupStatus.found)
            return LocaleStrings.of(status);
        Store current = store;
        auto keyIndex = findKey(*current, key);
        foreach (bundle; chain[0 .. length])
        {
            size_t at = bundle;
            if (bundle == rootBundle)
            {
                // A language partition's chain ends at the shared root bundle (BundleStore.root).
                current = store.root;
                keyIndex = findKey(*current, key);
                at = 0;
            }
            if (keyIndex < 0)
                continue;
            const start = current.bundleStarts[at];
            const end = current.bundleStarts[at + 1];
            const entry = findEntry(current.entryKeys[start .. end], cast(ushort) keyIndex);
            if (entry >= 0)
            {
                const value = current.entryValues[start + entry];
                LocaleStrings result;
                result.store = current;
                result.first = value >> 8;
                result.count = value & 0xFF;
                result.status = LookupStatus.found;
                return result;
            }
            if (current.selfStarts.length
                    && findEntry(current.selfKeys[current.selfStarts[at] .. current.selfStarts[at + 1]],
                        cast(ushort) keyIndex) >= 0)
            {
                LocaleStrings result;
                result.self = pooled(current.keyPool, current.keyRefs[keyIndex]);
                result.count = 1;
                result.status = LookupStatus.found;
                return result;
            }
        }
        return LocaleStrings.of(omittedTail ? LookupStatus.unsupported : LookupStatus.missing);
    }

    /// `ResourceBundle.containsKey`.
    bool containsKey(scope const(char)[] key) const pure nothrow @nogc
    {
        return get(key).found;
    }

    /// The bundle locale Java loads first, as `language_Script_REGION_variant` (root is `___`).
    string bundleKey() const pure nothrow @nogc
    {
        if (status != LookupStatus.found)
            return null;
        return chain[0] == rootBundle ? "___" : pooled(index.keyPool, index.keys[store.bundleLocales[chain[0]]]);
    }

    private void append(ushort bundle) pure nothrow @nogc
    {
        if (length && chain[length - 1] == bundle)
            return;
        if (length < maxChain)
            chain[length++] = bundle;
    }

    /// The rest of the chain after its first bundle.
    BundleRef parent() const pure nothrow @nogc
    {
        BundleRef rest;
        if (status != LookupStatus.found || length < 2)
            return rest;
        rest.store = store;
        rest.index = index;
        rest.length = cast(ubyte)(length - 1);
        rest.chain[0 .. rest.length] = chain[1 .. length];
        rest.omittedTail = omittedTail;
        rest.status = LookupStatus.found;
        return rest;
    }
}

/// The CLDR number bundles (`FormatData` number keys) of `locale` in the active data set.
BundleRef numberBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.numbers;

    const set = registrationFor(locale).set;
    return set ? bundleOf(set.numbers, set.index, locale) : baseBundleOf(&base.store, locale);
}

/// The CLDR date bundles (`FormatData` date-symbol and pattern keys) of `locale` in the active data set.
BundleRef dateBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.dates;

    // Through the resolver, so a program that reads only java.base's dates does not link the general machinery.
    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.dateBundle(registration.set, locale);
    return baseBundleOf(&base.store, locale);
}

/// The CLDR currency symbol bundles (`CurrencyNames` upper-case keys) of `locale` in the active data set.
BundleRef currencySymbolBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.currencysymbols;

    const set = registrationFor(locale).set;
    return set ? bundleOf(set.currencySymbols, set.index, locale) : baseBundleOf(&base.store, locale);
}

/// The CLDR currency display-name bundles (`CurrencyNames` lower-case keys) of `locale` in the active data set.
BundleRef currencyNameBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.currencynames;

    const set = registrationFor(locale).set;
    return set ? bundleOf(set.currencyNames, set.index, locale) : baseBundleOf(&base.store, locale);
}

/// The CLDR locale display-name bundles (`LocaleNames`) of `locale` in the active data set.
BundleRef localeNameBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.localenames;

    const set = registrationFor(locale).set;
    return set ? bundleOf(set.localeNames, set.index, locale) : baseBundleOf(&base.store, locale);
}

/// The date bundles of the adapter the `java.text` format services use for `locale` (`DateFormatSymbols`,
/// `DateFormat`).
BundleRef formatDateBundle(scope const LocaleId locale) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.dates;
    import baseCompat = flint.java.util.internal.locale.data.base.jredates;

    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.formatDateBundle(registration.set, locale);
    return baseBundleOf(baseAdapterIsCompat(locale) ? &baseCompat.store : &base.store, locale);
}

/++
`LocaleResources.getNumberStrings(rb, type)` of the adapter the format services use for `locale`: the strings of
`type` (`"NumberElements"` or `"NumberPatterns"`) for the numbering system `nu` (the locale's Unicode `nu` type,
or null), else the bundle's default numbering system, else the plain key.
+/
LocaleStrings numberStrings(scope const LocaleId locale, scope const(char)[] nu, scope const(char)[] type) nothrow @nogc
{
    const common = nu.length ? Common.none : formatCommonData(locale);
    if (common != Common.none)
    {
        if (type == "NumberElements")
            return LocaleStrings.constant(latinElements[]);
        if (type == "NumberPatterns")
            return LocaleStrings.constant(common == Common.root ? rootPatterns[] : englishPatterns[]);
    }
    return tableNumberStrings(locale, nu, type);
}

/// `numberStrings` from the tables, without the root and English fast path.
package LocaleStrings tableNumberStrings(scope const LocaleId locale, scope Text nu, scope Text type) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.numbers;
    import baseCompat = flint.java.util.internal.locale.data.base.jrenumbers;

    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.numberStrings(registration.set, locale, nu, type);
    const store = baseAdapterIsCompat(locale) ? &baseCompat.store : &base.store;
    return numberStringsIn(baseBundleOf(store, locale), nu, type);
}

/// `LocaleResources.getDecimalFormatSymbolsData()[0]`: the 13 `NumberElements` strings.
LocaleStrings decimalFormatSymbolsData(scope const LocaleId locale, scope const(char)[] nu) nothrow @nogc
{
    return numberStrings(locale, nu, "NumberElements");
}

/// `LocaleResources.getNumberPatterns()`: the decimal, currency, percent and accounting patterns.
LocaleStrings numberPatterns(scope const LocaleId locale, scope const(char)[] nu) nothrow @nogc
{
    return numberStrings(locale, nu, "NumberPatterns");
}

/// `Currency.getSymbol`'s provider lookup: the symbol of `code` (upper case) in `locale`, or `missing` when no
/// adapter names it (`Currency.getSymbol` then answers the code).
LocaleStrings currencySymbol(scope const LocaleId locale, scope const(char)[] code) nothrow @nogc
{
    const common = commonLocale(locale);
    if (common != Common.none && code == "USD")
        return LocaleStrings.constant(common == Common.root ? rootDollar[] : englishDollar[]);
    return tableCurrencySymbol(locale, code);
}

/// `currencySymbol` from the tables, without the root and English fast path.
package LocaleStrings tableCurrencySymbol(scope const LocaleId locale, scope const(char)[] code) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.currencysymbols;
    import baseCompat = flint.java.util.internal.locale.data.base.jrecurrencysymbols;

    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.currencySymbol(registration.set, locale, code);
    return basePool(locale, code, &base.store, &baseCompat.store);
}

/// `Currency.getDisplayName`'s provider lookup: the display name of `code`, whose key is the lower-case code.
LocaleStrings currencyDisplayName(scope const LocaleId locale, scope const(char)[] code) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.currencynames;
    import baseCompat = flint.java.util.internal.locale.data.base.jrecurrencynames;

    char[3] lower = void;
    if (code.length != 3)
        return LocaleStrings.init;
    foreach (i, c; code)
        lower[i] = c >= 'A' && c <= 'Z' ? cast(char)(c | 0x20) : c;
    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.currencyDisplayName(registration.set, locale, lower[]);
    return basePool(locale, lower[], &base.store, &baseCompat.store);
}

/// The `LocaleNameProvider` lookup: a `LocaleNames` entry (a language, script or region code, `%%` and a variant,
/// or a pattern key such as `DisplayNamePattern`).
LocaleStrings localeName(scope const LocaleId locale, scope const(char)[] key) nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.localenames;
    import baseCompat = flint.java.util.internal.locale.data.base.jrelocalenames;

    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.localeName(registration.set, locale, key);
    return basePool(locale, key, &base.store, &baseCompat.store);
}

/// Whether the `java.text` format services (`LocaleProviderAdapter.getAdapter`) use the COMPAT adapter for
/// `locale` rather than CLDR.
bool formatAdapterIsCompat(scope const LocaleId locale) nothrow @nogc
{
    const registration = registrationFor(locale);
    if (registration.set)
        return registration.resolver.formatAdapterIsCompat(registration.set, locale);
    return baseAdapterIsCompat(locale);
}

/// Java's available locales in the active data set, as language tags that `Locale.forLanguageTag` reads back to
/// them: `Locale.getAvailableLocales()`, which the format services' pool (`DecimalFormatSymbols`, `NumberFormat`,
/// `DateFormat`, `DateFormatSymbols`, `Calendar`) also returns. Java's array order comes from hash sets and varies
/// between runs; this list is sorted by language tag.
struct LocaleTagList
{
    private immutable(AvailableLocales)* data;

    /// The number of locales.
    size_t length() const pure nothrow @nogc
    {
        return data.tags.length;
    }

    /// The `index`th locale's language tag.
    string opIndex(size_t index) const pure nothrow @nogc
    in (index < length)
    {
        return pooled(data.tagPool, data.tags[index]);
    }
}

/// The available locales of the registered data: java.base's (root and English) until the application registers
/// some (D-JDK-12); the complete set's; or with language partitions, java.base's and the partitions' locales, as one
/// set sorted by language tag.
LocaleTagList availableLocaleTags() nothrow @nogc
{
    import base = flint.java.util.internal.locale.data.base.available;

    auto handle = registered.get();
    return LocaleTagList(handle && handle.available ? handle.available : &base.available);
}

/++
`LocaleResources.getCollationData` as `Collator.getInstance(locale)` reaches it: the tailoring rules that Java's
COMPAT (JRE) adapter appends to the root rules (`CollationRules.DEFAULTRULES`). `type` is the locale's `co` Unicode
extension type, or null; a type other than `standard` selects the `Rule.<type>` entry, and a bundle chain without it
gives empty rules, as Java's does. The rules are OpenJDK's CollationData, which java.base has only for root (empty),
so without a registered set every locale gets the root rules.
+/
string collationRules(scope const LocaleId locale, scope const(char)[] type) nothrow @nogc
{
    const registration = registrationFor(locale);
    if (registration.set && registration.set.compatCollation)
        return registration.resolver.collationRules(registration.set, locale, type);
    return null;
}

// ---------------------------------------------------------------------------------------------------------------
// Data sets (D-JDK-12: locale data is opt-in at composition). Until the application's composition root registers
// a set, such as flint.java.locale.all's complete one, the engine answers as a Java runtime without the
// jdk.localedata module: from java.base's CLDR and COMPAT root and English bundles, with the short resolution
// below. A registered set brings its tables and the complete resolver (aliases, irregular parents, the adapters'
// tag sets and the provider pool) as data, so neither is linked into a program that does not register it. The
// registration is one process-wide slot, as LoggerFactory.installProvider's, holding an immutable list of sets
// that each registration replaces.
//
// A language partition (LocaleTables.languages, flint.java.locale.languages) is the complete set's data for the
// locales of some languages: every bundle of those languages, the aliases, irregular parents and tag set entries
// their locales read, and its stores' chains end at the shared root bundles. A lookup goes to the first registered
// set that answers for the locale's language, with that set's resolver; a locale no set answers for keeps the
// java.base answer. So with only French registered, every fr locale answers as with the complete set and every
// other locale as without registration.

/// The functions that read a registered set; `completeResolver` is the one for sets that hold every adapter's
/// bundles.
struct LocaleResolver
{
    /// `tableNumberStrings`.
    LocaleStrings function(Tables, scope const LocaleId, scope Text, scope Text) nothrow @nogc numberStrings;
    /// `formatDateBundle`.
    BundleRef function(Tables, scope const LocaleId) nothrow @nogc formatDateBundle;
    /// `tableCurrencySymbol`.
    LocaleStrings function(Tables, scope const LocaleId, scope Text) nothrow @nogc currencySymbol;
    /// `currencyDisplayName`, given the lower-case key.
    LocaleStrings function(Tables, scope const LocaleId, scope Text) nothrow @nogc currencyDisplayName;
    /// `localeName`.
    LocaleStrings function(Tables, scope const LocaleId, scope Text) nothrow @nogc localeName;
    /// `formatAdapterIsCompat`.
    bool function(Tables, scope const LocaleId) nothrow @nogc formatAdapterIsCompat;
    /// `collationRules`.
    string function(Tables, scope const LocaleId, scope Text) nothrow @nogc collationRules;
    /// `dateBundle`.
    BundleRef function(Tables, scope const LocaleId) nothrow @nogc dateBundle;
}

/// The resolver for a complete set: Java's adapter choice, chains and provider pool over the set's tag sets.
immutable LocaleResolver completeResolver = LocaleResolver(&setNumberStrings,
        &setFormatDateBundle, &setCurrencySymbol,
        &setCurrencyDisplayName, &setLocaleName, &setAdapterIsCompat, &setCollationRules, &setDateBundle);

/// A registered set and the resolver that reads it.
private struct Registration
{
    Tables set;
    immutable(LocaleResolver)* resolver;
}

/// The handle the registration functions publish: the registered sets, in registration order, and the
/// available-locale lists they give. Never changed once published.
private final class TablesHandle
{
    immutable(Registration)[] sets;
    immutable(AvailableLocales)* available; // null: java.base's

    this(immutable(Registration)[] sets, immutable(AvailableLocales)* available) pure nothrow @nogc
    {
        this.sets = sets;
        this.available = available;
    }
}

private shared ProcessSlot!TablesHandle registered;

/// Make `tables`, read by `resolver`, the engine's only data set; null restores the java.base set. Call it from the
/// composition root, before any locale-sensitive work.
void registerLocaleTables(immutable(LocaleTables)* tables, immutable(LocaleResolver)* resolver = null) nothrow
{
    registered.set(tables is null || resolver is null
            ? null : new TablesHandle([immutable Registration(tables, resolver)], tables.available));
}

/++
Add a language partition (`LocaleTables.languages` set) to the engine's data, read by the complete resolver: from
then on the locales of its languages answer from it, and every other locale as before. A registered set that
answers for every locale (the complete set) already covers it, so the call then changes nothing; registering a
partition twice is one registration. The available locales become java.base's and the registered partitions'
locales, as one set sorted by language tag. Call it from the composition root, before any locale-sensitive work.
+/
void registerLocalePartition(immutable(LocaleTables)* partition) nothrow
in (partition !is null && partition.languages.length)
{
    while (true)
    {
        auto current = registered.get();
        immutable(Registration)[] sets;
        if (current !is null)
        {
            foreach (entry; current.sets)
                if (entry.set is partition || entry.set.languages is null)
                    return;
            sets = current.sets;
        }
        sets ~= immutable Registration(partition, &completeResolver);
        if (registered.compareAndSet(current, new TablesHandle(sets, joinedAvailable(sets))))
            return;
    }
}

/// java.base's available locales and those of the language partitions `sets`, as one set sorted by language tag,
/// whatever the registration order: each list is sorted and no locale is in two of them, so each step takes the
/// least tag after the previous one.
private immutable(AvailableLocales)* joinedAvailable(scope immutable(Registration)[] sets) pure nothrow
{
    import base = flint.java.util.internal.locale.data.base.available;

    string pool;
    immutable(uint)[] tags;
    string last;
    while (true)
    {
        string next;
        void consider(immutable(AvailableLocales)* list)
        {
            size_t low;
            size_t high = list.tags.length;
            while (low < high)
            {
                const middle = (low + high) / 2;
                if (pooled(list.tagPool, list.tags[middle]) <= last)
                    low = middle + 1;
                else
                    high = middle;
            }
            if (low < list.tags.length)
            {
                const tag = pooled(list.tagPool, list.tags[low]);
                if (next is null || tag < next)
                    next = tag;
            }
        }

        consider(&base.available);
        foreach (entry; sets)
            if (entry.set.available !is null)
                consider(entry.set.available);
        if (next is null)
            break;
        tags ~= cast(uint)(pool.length << 8 | next.length);
        pool ~= next;
        last = next;
    }
    return new immutable AvailableLocales(pool, tags);
}

/// The first registered data set (the complete set, or the first language partition registered), or null for the
/// java.base set.
immutable(LocaleTables)* activeTables() nothrow @nogc
{
    auto handle = registered.get();
    return handle is null ? null : handle.sets[0].set;
}

/// Whether a registered data set (the complete set or a language partition) answers for `locale`; false when the
/// java.base set does.
bool answersFromRegisteredSet(scope const LocaleId locale) nothrow @nogc
{
    return registrationFor(locale).set !is null;
}

/// The registered set that answers for `locale`, or a null set for the java.base set.
pragma(inline, false) private Registration registrationFor(scope const LocaleId locale) nothrow @nogc
{
    auto handle = registered.get();
    if (handle !is null)
        foreach (entry; handle.sets)
            if (entry.set.languages is null || listedLanguage(entry.set.languages, locale.language))
                return entry;
    return Registration.init;
}

/// Whether the sorted `languages` hold `language`.
private bool listedLanguage(scope immutable(string)[] languages, scope const(char)[] language) pure nothrow @nogc
{
    size_t low;
    size_t high = languages.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        if (languages[middle] < language)
            low = middle + 1;
        else if (languages[middle] > language)
            high = middle;
        else
            return true;
    }
    return false;
}

private immutable(BundleIndex)* indexOf(immutable(LocaleTables)* set) nothrow @nogc
{
    return set ? set.index : &baseIndex.index;
}

private alias baseIndex = imported!"flint.java.util.internal.locale.data.base.index";

/// `LocaleProviderAdapter.getAdapter` in java.base: CLDR lists root and English, COMPAT root ("") and English and
/// recognizes the three legacy locales, so COMPAT serves a locale whose `toString()` is empty (no language and no
/// country, other than root itself) and one whose candidates reach a legacy locale (ja_JP_JP, th_TH_TH, no_NO_NY,
/// which every nn locale lists) before root; every other locale reaches a CLDR-supported candidate first.
private bool baseAdapterIsCompat(scope const LocaleId locale) pure nothrow @nogc
{
    if (!locale.language.length && !locale.region.length)
        return locale.script.length || locale.variant.length || locale.extensions;
    if (locale.language == "nn")
        return true;
    size_t end;
    while (end < locale.variant.length && locale.variant[end] != '_')
        ++end;
    const first = locale.variant[0 .. end];
    return (locale.language == "ja" && locale.region == "JP" && first == "JP") || (locale.language == "th"
            && locale.region == "TH" && first == "TH") || (locale.language == "no"
            && locale.region == "NO" && first == "NY");
}

/++
The bundle chain of a java.base store for `locale`, without the general candidate machinery: java.base holds the
CLDR root, en and en_US_POSIX bundles and the COMPAT root, en and en_US ones, so the chain starts at the most
specific of those that `locale`'s candidates reach and follows the store's parent links. CLDR's irregular parents
that java.base keeps name a language and script (en_Dsrt and en_Shaw go to root, hi_Latn to en_IN) and win over
the later candidates; its two language aliases lead to English from English tags, so they change nothing.
+/
private BundleRef baseBundleOf(Store store, scope const LocaleId locale) nothrow @nogc
{
    const start = baseStart(store, locale);
    BundleRef result;
    result.store = store;
    result.index = &baseIndex.index;
    // A start the store lacks (en_US_POSIX has no currency or name bundle) falls back as its candidates do.
    foreach (key; [start, "en___", "___"])
    {
        if (key != start && key.length >= start.length)
            continue;
        const global = findBundleKey(baseIndex.index, key);
        const present = global < 0 ? -1 : findEntry(store.bundleLocales, cast(ushort) global);
        if (present < 0)
            continue;
        result.append(cast(ushort) present);
        for (uint up = store.bundleParents[present]; up != noBundle; up = store.bundleParents[up])
            result.append(cast(ushort) up);
        result.status = LookupStatus.found;
        return result;
    }
    return result;
}

/// The most specific java.base bundle `locale`'s candidates reach in a store of that kind.
private string baseStart(Store store, scope const LocaleId locale) nothrow @nogc
{
    const(char)[] parent = store.plainCandidates ? null : baseParent(locale);
    if (parent !is null)
        return parent.length > 3 && parent[0 .. 3] == "en_" ? "en___" : "___";
    if (locale.language != "en")
        return "___";
    if (store.plainCandidates)
        return locale.region == "US" ? "en__US_" : "en___";
    size_t end;
    while (end < locale.variant.length && locale.variant[end] != '_')
        ++end;
    return locale.region == "US" && locale.variant[0 .. end] == "POSIX" ? "en__US_POSIX" : "en___";
}

/// The irregular parent java.base keeps for `locale`'s language and script, or null.
private const(char)[] baseParent(scope const LocaleId locale) nothrow @nogc
{
    const index = &baseIndex.index;
    for (size_t i; i + 1 < index.parents.length; i += 2)
    {
        const child = Key.parse(pooled(index.parentPool, index.parents[i]));
        if (child.part(0) == locale.language && child.part(1).length
                && child.part(1) == locale.script && !child.part(2).length && !child.part(3).length)
            return pooled(index.parentPool, index.parents[i + 1]);
    }
    return null;
}

/// The provider pool in java.base: COMPAT supports a subset of CLDR's locales, so CLDR answers first wherever
/// either does, and COMPAT only when CLDR has no value.
private LocaleStrings basePool(scope const LocaleId locale, scope Text key,
        immutable(BundleStore)* cldr, immutable(BundleStore)* compat) nothrow @nogc
{
    const value = baseBundleOf(cldr, locale).get(key);
    return value.found ? value : baseBundleOf(compat, locale).get(key);
}

/// `getNumberStrings` over one chain: `<nu>.type`, then `<DefaultNumberingSystem>.type`, then `type`.
private LocaleStrings numberStringsIn(const BundleRef bundle, scope Text nu, scope Text type) nothrow @nogc
{
    if (bundle.status != LookupStatus.found)
        return LocaleStrings.of(bundle.status);
    char[48] key = void;
    if (nu.length)
    {
        const found = bundle.get(dotted(key, nu, type));
        if (found.found)
            return found;
    }
    const system = bundle.get("DefaultNumberingSystem");
    if (system.found)
    {
        const found = bundle.get(dotted(key, system.text, type));
        if (found.found)
            return found;
    }
    return bundle.get(type);
}

// The complete resolver: Java's adapter choice, chains and provider pool over a registered set's tag sets.

private LocaleStrings setNumberStrings(immutable(LocaleTables)* set, scope const LocaleId locale,
        scope Text nu, scope Text type) nothrow @nogc
{
    const store = setAdapterIsCompat(set, locale) ? set.compatNumbers : set.numbers;
    return numberStringsIn(bundleOf(store, set.index, locale), nu, type);
}

private BundleRef setDateBundle(immutable(LocaleTables)* set, scope const LocaleId locale) nothrow @nogc
{
    return bundleOf(set.dates, set.index, locale);
}

private BundleRef setFormatDateBundle(immutable(LocaleTables)* set, scope const LocaleId locale) nothrow @nogc
{
    return bundleOf(setAdapterIsCompat(set, locale) ? set.compatDates : set.dates, set.index, locale);
}

private LocaleStrings setCurrencySymbol(Tables set, scope const LocaleId locale, scope Text code) nothrow @nogc
{
    return poolLookup(locale, code, Adapters(set.currencySymbols, Tags(set.cldrTags, set.index,
            Support.listed), set.compatCurrencySymbols, Tags(set.compatCurrencyTags, set.index,
            Support.listed), set.index));
}

private LocaleStrings setCurrencyDisplayName(Tables set, scope const LocaleId locale, scope Text lower) nothrow @nogc
{
    return poolLookup(locale, lower, Adapters(set.currencyNames, Tags(set.cldrTags, set.index,
            Support.listed), set.compatCurrencyNames, Tags(set.compatCurrencyTags, set.index,
            Support.listed), set.index));
}

private LocaleStrings setLocaleName(Tables set, scope const LocaleId locale, scope Text key) nothrow @nogc
{
    return poolLookup(locale, key, Adapters(set.localeNames, Tags(set.cldrTags, set.index,
            Support.cldr), set.compatLocaleNames, Tags(set.compatLocaleNameTags, set.index,
            Support.compat), set.index));
}

private bool setAdapterIsCompat(immutable(LocaleTables)* set, scope const LocaleId locale) nothrow @nogc
{
    const cldr = Tags(set.cldrTags, set.index, Support.cldr);
    const compat = Tags(set.compatFormatTags, set.index, Support.compat);
    if (cldr.supports(locale))
        return false;
    if (compat.supports(locale))
        return true;
    Candidates lookup;
    defaultCandidates(Key.of(locale.language, locale.script, locale.region, locale.variant), lookup);
    foreach (ref candidate; lookup.items[0 .. lookup.length])
    {
        const id = candidate.id;
        if (!locale.extensions && id == LocaleId(locale.language, locale.script, locale.region, locale.variant))
            continue;
        if (cldr.supports(id))
            return false;
        if (compat.supports(id))
            return true;
    }
    return false;
}

/++
`LocaleProviderAdapter.getAdapter(CollatorProvider.class, locale)` and the provider's `getCollationData`: CLDR has no
collator provider, so the COMPAT adapter serves a locale it supports or whose other default candidates reach one it
supports (root always is, so the FALLBACK adapter's root rules are never reached), and reads its bundle chain of the
requested locale.
+/
private string setCollationRules(Tables set, scope const LocaleId locale, scope Text type) nothrow @nogc
{
    if (set.compatCollation is null || !compatServes(Tags(set.compatCollationTags, set.index, Support.compat), locale))
        return null;
    char[48] buffer = void;
    const key = !type.length || equalsIgnoreAsciiCase(type, "standard") ? "Rule" : dotted(buffer, "Rule", type);
    if (!key.length)
        return null;
    const value = bundleOf(set.compatCollation, set.index, locale).get(key);
    if (!value.found)
        return null;
    size_t index;
    foreach (c; value[0])
        index = index * 10 + (c - '0');
    return index < set.collationTexts.length ? set.collationTexts[index] : null;
}

// Whether `getAdapter` picks the COMPAT adapter, whose provider supports `compat`'s locales: for `locale` itself or
// for the first of its other default candidates that one of the adapters supports.
private bool compatServes(const Tags compat, scope const LocaleId locale) nothrow @nogc
{
    if (compat.supports(locale))
        return true;
    Candidates lookup;
    defaultCandidates(Key.of(locale.language, locale.script, locale.region, locale.variant), lookup);
    foreach (ref candidate; lookup.items[0 .. lookup.length])
    {
        const id = candidate.id;
        if (!locale.extensions && id == LocaleId(locale.language, locale.script, locale.region, locale.variant))
            continue;
        if (compat.supports(id))
            return true;
    }
    return false;
}

private bool equalsIgnoreAsciiCase(scope const(char)[] a, scope const(char)[] b) pure nothrow @nogc
{
    if (a.length != b.length)
        return false;
    foreach (i; 0 .. a.length)
    {
        const x = a[i] >= 'A' && a[i] <= 'Z' ? a[i] | 0x20 : a[i];
        const y = b[i] >= 'A' && b[i] <= 'Z' ? b[i] | 0x20 : b[i];
        if (x != y)
            return false;
    }
    return true;
}

/// `CalendarDataUtility.findRegionOverride`: the region of a well-formed `rg` type (two ASCII letters and
/// `zzzz`), upper case in `buffer`, or null.
const(char)[] regionOverride(scope const(char)[] rg, return ref char[2] buffer) pure nothrow @nogc
{
    if (rg.length != 6)
        return null;
    foreach (i; 0 .. 2)
    {
        const c = rg[i] & ~0x20;
        if (c < 'A' || c > 'Z')
            return null;
        buffer[i] = cast(char) c;
    }
    foreach (c; rg[2 .. $])
        if ((c & ~0x20) != 'Z')
            return null;
    return buffer[];
}

/++
`CalendarDataUtility.findRegionOverride(locale)` itself, for callers that hold a `java.util.Locale` (`L`): `locale`
with the region of a well-formed `rg` type, as `new Locale.Builder().setLocale(locale).setRegion(region).build()`
makes it, else `locale`. The engine's own lookups take `regionOverride` into a `LocaleId` instead, without a new
`Locale`.
+/
L findRegionOverride(L)(const L locale)
{
    const rg = locale.getUnicodeLocaleType("rg");
    char[2] buffer;
    const region = rg.isNull ? null : regionOverride(rg.get, buffer);
    if (region is null)
        return locale;
    return L.forLanguageTag(withRegion(locale.toLanguageTag(), region));
}

/// The language tag `tag` with `region` as its region subtag, replaced or inserted after the language, extended
/// languages and script.
private string withRegion()(string tag, scope const(char)[] region) pure nothrow
{
    static size_t subtagEnd(string text, size_t start) pure nothrow @nogc
    {
        while (start < text.length && text[start] != '-')
            ++start;
        return start;
    }

    static bool all(string text, bool digits) pure nothrow @nogc
    {
        foreach (c; text)
            if (digits ? (c < '0' || c > '9') : ((c | 0x20) < 'a' || (c | 0x20) > 'z'))
                return false;
        return true;
    }

    size_t at = subtagEnd(tag, 0);
    while (at < tag.length)
    {
        const next = subtagEnd(tag, at + 1);
        const subtag = tag[at + 1 .. next];
        if ((subtag.length == 3 || subtag.length == 4) && all(subtag, false))
        {
            at = next; // an extended language or the script
            continue;
        }
        if ((subtag.length == 2 && all(subtag, false)) || (subtag.length == 3 && all(subtag, true)))
            return tag[0 .. at] ~ "-" ~ region ~ tag[next .. $];
        break;
    }
    return tag[0 .. at] ~ "-" ~ region ~ tag[at .. $];
}

unittest
{
    import flint.java.util.locale : Locale;

    // Temurin 21.0.13+9's CalendarDataUtility.findRegionOverride, as Locale.toString().
    static immutable string[2][] cases = [
        ["en-US-u-rg-gbzzzz", "en_GB_#u-rg-gbzzzz"], ["und-u-rg-gbzzzz", "_GB_#u-rg-gbzzzz"],
        ["zh-Hant-TW-u-rg-cnzzzz", "zh_CN_#Hant_u-rg-cnzzzz"], ["en-u-rg-zzzz",
            "en__#u-rg-zzzz"],
        ["en-US-POSIX-u-ca-gregory-rg-dezzzz", "en_DE_POSIX_#u-ca-gregory-rg-dezzzz"],
        ["en-u-rg-GBZZZZ", "en_GB_#u-rg-gbzzzz"], ["en-u-rg-g1zzzz", "en__#u-rg-g1zzzz"], [
            "en", "en"
        ], ["en-US-u-rg-uszzzz-x-private", "en_US_#u-rg-uszzzz-x-private"],
        ["sr-Latn-u-rg-bazzzz", "sr_BA_#Latn_u-rg-bazzzz"],
        ["en-US-u-rg-gbzzzz-x-lvariant-POSIX", "en_GB_POSIX_#u-rg-gbzzzz"],
    ];
    foreach (c; cases)
        assert(findRegionOverride(Locale.forLanguageTag(c[0])).toString() == c[1], c[0]);
    // A locale without a usable rg type is returned as it is.
    assert(findRegionOverride(Locale.US) == Locale.US);
}

// ---------------------------------------------------------------------------------------------------------------
// Root and English fast paths (jdk-port.md rule 4): the default locales' number data and dollar sign without the
// tables. The tests check them against the tables.

/// The root and English data the engine keeps as constants (`formatCommonData`).
enum CommonData : ubyte
{
    none, /// Read from the tables.
    root, /// CLDR root's.
    english, /// CLDR en's (en and en_US).
}

private alias Common = CommonData;

/++
Whether the `java.text` format services read `locale`'s data from CLDR's root or English bundle, which the
engine's callers may keep as constants instead of reading a table (jdk-port.md rule 4): with a registered set, root
(without extensions), en and en_US; without one (D-JDK-12), every locale that java.base's CLDR adapter serves from
root or en: no script (whose irregular parents the tables hold), not a COMPAT locale, and not en_US_POSIX. The
numbering system (`nu`) and the calendar are the caller's to check. Reads no table.
+/
CommonData formatCommonData(scope const LocaleId locale) nothrow @nogc
{
    if (registrationFor(locale).set)
        return commonLocale(locale);
    if (locale.script.length || baseAdapterIsCompat(locale))
        return Common.none;
    if (locale.language != "en")
        return Common.root;
    size_t end;
    while (end < locale.variant.length && locale.variant[end] != '_')
        ++end;
    return locale.region == "US" && locale.variant[0 .. end] == "POSIX" ? Common.none : Common.english;
}

private Common commonLocale(scope const LocaleId locale) pure nothrow @nogc
{
    if (locale.script.length || locale.variant.length)
        return Common.none;
    if (!locale.language.length && !locale.region.length)
        return locale.extensions ? Common.none : Common.root;
    if (locale.language == "en" && (!locale.region.length || locale.region == "US"))
        return Common.english;
    return Common.none;
}

private immutable string[13] latinElements = [
    ".", ",", ";", "%", "0", "#", "-", "E", "‰", "∞", "NaN", "", ""
];
private immutable string[4] rootPatterns = ["#,##0.###", "¤ #,##0.00", "#,##0%", ""];
private immutable string[4] englishPatterns = [
    "#,##0.###", "¤#,##0.00", "#,##0%", "¤#,##0.00;(¤#,##0.00)"
];
private immutable string[1] rootDollar = ["US$"];
private immutable string[1] englishDollar = ["$"];

// ---------------------------------------------------------------------------------------------------------------
// Bundle chains

private enum ushort noBundle = 0xFFFF;
private enum maxKey = 64;
private enum maxCandidates = 32;
private enum maxChain = 12;

/// A bundle locale key, `language_Script_REGION_variant`, in a fixed buffer.
private struct Key
{
    char[maxKey] text = void;
    ubyte length;
    bool valid = true; /// False when a part does not fit, so no bundle can match it.

    static Key of(scope const(char)[] language, scope const(char)[] script, scope const(char)[] region,
            scope const(char)[] variant) pure nothrow @nogc
    {
        Key key;
        key.append(language);
        key.append("_");
        key.append(script);
        key.append("_");
        key.append(region);
        key.append("_");
        key.append(variant);
        return key;
    }

    static Key parse(scope const(char)[] text) pure nothrow @nogc
    {
        Key key;
        key.append(text);
        return key;
    }

    private void append(scope const(char)[] part) pure nothrow @nogc
    {
        if (length + part.length > maxKey)
        {
            valid = false;
            return;
        }
        text[length .. length + part.length] = part[];
        length = cast(ubyte)(length + part.length);
    }

    const(char)[] value() return const pure nothrow @nogc
    {
        return text[0 .. length];
    }

    /// The four parts.
    const(char)[] part(size_t which) return const pure nothrow @nogc
    {
        size_t start;
        size_t index;
        foreach (i; 0 .. length)
            if (text[i] == '_' && index < 3)
            {
                if (index == which)
                    return text[start .. i];
                ++index;
                start = i + 1;
            }
        return index == which ? text[start .. length] : null;
    }

    /// The locale of this key, without extensions.
    LocaleId id() return const pure nothrow @nogc
    {
        return LocaleId(part(0), part(1), part(2), part(3), false);
    }

    bool opEquals(const ref Key other) const pure nothrow @nogc
    {
        return valid == other.valid && value == other.value;
    }

    size_t toHash() const pure nothrow @nogc
    {
        return hashOf(value);
    }

    bool root() const pure nothrow @nogc
    {
        return value == "___";
    }
}

private struct Candidates
{
    Key[maxCandidates] items = void;
    size_t length;

    void add(Key key) pure nothrow @nogc
    {
        if (length < maxCandidates)
            items[length++] = key;
    }

    void truncate(size_t count) pure nothrow @nogc
    {
        if (count < length)
            length = count;
    }
}

/// The bundle chain of `store` Java loads for `locale`.
private BundleRef bundleOf(Store store, Index* index, scope const LocaleId locale) nothrow @nogc
{
    Candidates candidates;
    if (store.plainCandidates)
        defaultCandidates(Key.of(locale.language, locale.script, locale.region, locale.variant), candidates);
    else
        candidateLocales(*index, locale, candidates);
    BundleRef result;
    result.store = store;
    result.index = index;
    foreach (ref candidate; candidates.items[0 .. candidates.length])
    {
        const present = bundleIndex(*store, *index, candidate);
        if (present == absent)
            continue;
        if (present == omitted)
        {
            if (!result.length)
                result.status = LookupStatus.unsupported;
            else
                result.omittedTail = true;
            return result;
        }
        result.append(cast(ushort) present);
        if (!store.plainCandidates)
        {
            // A CLDR bundle goes on to the parent Java links it to; the shared root bundle ends the chain.
            for (auto up = cast(ushort) present; up != rootBundle && store.bundleParents[up] != noBundle;
                    )
            {
                up = store.bundleParents[up];
                result.append(up);
            }
            break;
        }
    }
    if (result.length)
        result.status = LookupStatus.found;
    return result;
}

private enum ptrdiff_t absent = -1;
private enum ptrdiff_t omitted = -2;

/// The index of the bundle of `candidate` in `store` (`rootBundle` for a language partition's shared root bundle),
/// `absent` when Java has none, or `omitted` when Java has one that the store does not keep.
private ptrdiff_t bundleIndex(ref immutable BundleStore store, ref Index index, ref const Key candidate) nothrow @nogc
{
    if (!candidate.valid)
        return absent;
    if (store.root !is null && candidate.root)
        return rootBundle;
    const global = findBundleKey(index, candidate.value);
    if (global < 0)
        return absent;
    const present = findEntry(store.bundleLocales, cast(ushort) global);
    if (present >= 0)
        return present;
    return findEntry(store.omittedLocales, cast(ushort) global) >= 0 ? omitted : absent;
}

/// The CLDR and COMPAT adapters' stores and language tag sets for one name service.
private struct Adapters
{
    immutable(BundleStore)* cldr;
    Tags cldrTags;
    immutable(BundleStore)* compat;
    Tags compatTags;
    immutable(BundleIndex)* index;
}

/// How an adapter's provider decides `isSupportedLocale` from its language tag set.
private enum Support
{
    cldr, /// `CLDRLocaleProviderAdapter.isSupportedProviderLocale`
    compat, /// `JRELocaleProviderAdapter.isSupportedProviderLocale`
    listed, /// `LocaleServiceProvider.isSupportedLocale`: the locale without extensions is a listed one
}

/// An adapter's language tag set for one category, and how its provider reads it.
private struct Tags
{
    immutable(TagSet)* set;
    immutable(BundleIndex)* index; // for CLDR's aliases
    Support kind;

    bool contains(scope const(char)[] tag) const pure nothrow @nogc
    {
        size_t low;
        size_t high = set.tags.length;
        while (low < high)
        {
            const middle = (low + high) / 2;
            const name = pooled(set.pool, set.tags[middle]);
            if (name < tag)
                low = middle + 1;
            else if (name > tag)
                high = middle;
            else
                return true;
        }
        return false;
    }

    bool supports(scope const LocaleId locale) const pure nothrow @nogc
    {
        final switch (kind)
        {
        case Support.cldr:
            return cldrSupports(locale);
        case Support.compat:
            return compatSupports(locale);
        case Support.listed:
            return listedSupports(locale);
        }
    }

    // CLDRLocaleProviderAdapter.isSupportedProviderLocale: root, the tag, or getEquivalentLoc's tag (nb for no and
    // no_NO, else the CLDR alias). Locale.toString() carries the extensions, and so does the aliased tag.
    private bool cldrSupports(scope const LocaleId locale) const pure nothrow @nogc
    {
        char[maxKey] tagBuffer = void;
        if ((isRoot(locale) && !locale.extensions) || contains(languageTag(locale, tagBuffer)))
            return true;
        char[maxKey] nameBuffer = void;
        const name = oldName(locale, nameBuffer);
        if (!locale.extensions && (name == "no" || name == "no-NO"))
            return contains("nb");
        const replacement = aliasOf(*index, locale);
        if (!replacement.length)
            return false;
        const key = Key.parse(replacement);
        return contains(languageTag(key.id, tagBuffer));
    }

    // JRELocaleProviderAdapter.isSupportedProviderLocale: root, the tag or the old name of the locale without
    // extensions, or one of the three legacy locales.
    private bool compatSupports(scope const LocaleId locale) const pure nothrow @nogc
    {
        char[maxKey] tagBuffer = void;
        if ((isRoot(locale) && !locale.extensions) || contains(languageTag(locale, tagBuffer)))
            return true;
        char[maxKey] nameBuffer = void;
        const name = oldName(locale, nameBuffer);
        return contains(name) || isLegacy(name);
    }

    // LocaleServiceProvider.isSupportedLocale: the locale without extensions is one of toLocaleArray(tags).
    private bool listedSupports(scope const LocaleId locale) const pure nothrow @nogc
    {
        char[maxKey] nameBuffer = void;
        const name = oldName(locale, nameBuffer);
        if (isLegacy(name))
            return contains(name);
        char[maxKey] tagBuffer = void;
        return contains(languageTag(locale, tagBuffer)) || (isRoot(locale) && contains(""));
    }

    private static bool isRoot(scope const LocaleId locale) pure nothrow @nogc
    {
        return !locale.language.length && !locale.script.length && !locale.region.length && !locale.variant.length;
    }

    private static bool isLegacy(scope const(char)[] name) pure nothrow @nogc
    {
        return name == "ja-JP-JP" || name == "th-TH-TH" || name == "no-NO-NY";
    }
}

/// `Locale.toLanguageTag()` of `locale` without extensions; null when it does not fit.
private const(char)[] languageTag(scope const LocaleId locale, return ref char[maxKey] buffer) pure nothrow @nogc
{
    size_t length;
    bool fits = true;
    void put(scope const(char)[] part)
    {
        if (length + part.length + 1 > buffer.length)
        {
            fits = false;
            return;
        }
        if (length)
            buffer[length++] = '-';
        buffer[length .. length + part.length] = part[];
        length += part.length;
    }

    if (locale.language == "no" && locale.region == "NO" && locale.variant == "NY")
    {
        // Java writes Norwegian Nynorsk's legacy locale as nn-NO.
        put("nn");
        if (locale.script.length)
            put(locale.script);
        put("NO");
        return fits ? buffer[0 .. length] : null;
    }
    put(locale.language.length ? locale.language : "und");
    if (locale.script.length)
        put(locale.script);
    if (locale.region.length)
        put(locale.region);
    bool privateUse;
    for (size_t start; start < locale.variant.length;)
    {
        size_t end = start;
        while (end < locale.variant.length && locale.variant[end] != '_')
            ++end;
        const subtag = locale.variant[start .. end];
        if (!privateUse && !bcp47Variant(subtag))
        {
            put("x");
            put("lvariant");
            privateUse = true;
        }
        put(subtag);
        start = end + 1;
    }
    return fits ? buffer[0 .. length] : null;
}

/// `Locale.toString()` of `locale` without extensions, with `_` replaced by `-` (the JRE adapter's "old name").
private const(char)[] oldName(scope const LocaleId locale, return ref char[maxKey] buffer) pure nothrow @nogc
{
    size_t length;
    bool fits = true;
    void put(scope const(char)[] part)
    {
        if (length + part.length > buffer.length)
        {
            fits = false;
            return;
        }
        foreach (i, c; part)
            buffer[length + i] = c == '_' ? '-' : c;
        length += part.length;
    }

    const language = locale.language.length != 0;
    const region = locale.region.length != 0;
    const variant = locale.variant.length != 0;
    const script = locale.script.length != 0;
    put(locale.language);
    if (region || (language && (variant || script)))
    {
        put("-");
        put(locale.region);
    }
    if (variant && (language || region))
    {
        put("-");
        put(locale.variant);
    }
    if (script && (language || region))
    {
        put("-#");
        put(locale.script);
    }
    return fits ? buffer[0 .. length] : null;
}

/// `LocaleServiceProviderPool.getLocalizedObjectImpl` over the CLDR and COMPAT adapters: for each lookup locale
/// (`ResourceBundle.Control`'s candidates of `locale`), each adapter that supports it, CLDR first, answers `key` from
/// its own chain for `locale`; the first answer wins.
private LocaleStrings poolLookup(scope const LocaleId locale, scope Text key, const Adapters adapters) nothrow @nogc
{
    Candidates lookup;
    defaultCandidates(Key.of(locale.language, locale.script, locale.region, locale.variant), lookup);
    LocaleStrings cldrValue;
    LocaleStrings compatValue;
    bool cldrRead;
    bool compatRead;
    foreach (ref current; lookup.items[0 .. lookup.length])
    {
        if (!current.valid)
            continue;
        const id = current.id;
        if (adapters.cldrTags.supports(id))
        {
            if (!cldrRead)
            {
                cldrValue = bundleOf(adapters.cldr, adapters.index, locale).get(key);
                cldrRead = true;
            }
            if (cldrValue.status != LookupStatus.missing)
                return cldrValue;
        }
        if (adapters.compatTags.supports(id))
        {
            if (!compatRead)
            {
                compatValue = bundleOf(adapters.compat, adapters.index, locale).get(key);
                compatRead = true;
            }
            if (compatValue.status != LookupStatus.missing)
                return compatValue;
        }
    }
    return LocaleStrings.init;
}

/// `CLDRLocaleProviderAdapter.getCandidateLocales`: aliases, the default candidate list, and irregular parents.
private void candidateLocales(ref Index index, scope const LocaleId locale, ref Candidates list) pure nothrow @nogc
{
    Key base = Key.of(locale.language, locale.script, locale.region, locale.variant);
    const replacement = aliasOf(index, locale);
    if (replacement.length)
        base = Key.parse(replacement);
    defaultCandidates(base, list);
    applyParentLocales(index, list, 0);
}

/// `CLDRLocaleProviderAdapter.applyParentLocales`, from candidate `from` on.
private void applyParentLocales(ref Index index, ref Candidates candidates, size_t from) pure nothrow @nogc
{
    foreach (i; from .. candidates.length)
    {
        const candidate = candidates.items[i];
        if (candidate.root)
            continue;
        const parentText = parentOf(index, candidate.value);
        if (!parentText.length)
            continue;
        const parent = Key.parse(parentText);
        if (i + 1 < candidates.length && candidates.items[i + 1] == parent)
            continue;
        candidates.truncate(i + 1);
        if (parent.value == "nb___" || parent.value == "no___")
        {
            candidates.add(Key.parse("no___"));
            candidates.add(Key.parse("___"));
        }
        else
        {
            const start = candidates.length;
            defaultCandidates(parent, candidates);
            applyParentLocales(index, candidates, start);
        }
        return;
    }
}

/// `ResourceBundle.Control.getCandidateLocales` (the `CandidateListCache`).
private void defaultCandidates(const Key base, ref Candidates candidates) pure nothrow @nogc
{
    const(char)[] language = base.part(0);
    const(char)[] script = base.part(1);
    const(char)[] region = base.part(2);
    const(char)[] variant = base.part(3);
    if (language == "no" && region == "NO" && variant == "NY")
    {
        // Norwegian Nynorsk: nn's list with no_NO_NY, no_NO and no before root.
        nynorsk(script, region, null, candidates);
        return;
    }
    if (language == "no" || language == "nb")
    {
        bokmal(script, region, variant, language == "no", candidates);
        return;
    }
    if (language == "nn")
    {
        nynorsk(script, region, variant, candidates);
        return;
    }
    if (language == "zh" && !script.length && region.length)
    {
        if (region == "TW" || region == "HK" || region == "MO")
            script = "Hant";
        else if (region == "CN" || region == "SG")
            script = "Hans";
    }
    defaultList(language, script, region, variant, candidates);
}

private void nynorsk(scope const(char)[] script, scope const(char)[] region, scope const(char)[] variant,
        ref Candidates candidates) pure nothrow @nogc
{
    Candidates list;
    defaultList("nn", script, region, variant, list);
    foreach (ref entry; list.items[0 .. list.length])
        if (!entry.root)
            candidates.add(entry);
    candidates.add(Key.parse("no__NO_NY"));
    candidates.add(Key.parse("no__NO_"));
    candidates.add(Key.parse("no___"));
    candidates.add(Key.parse("___"));
}

/// Norwegian Bokmål: every entry of nb's list followed (or, for `no`, preceded) by the same entry with `no`.
private void bokmal(scope const(char)[] script, scope const(char)[] region,
        scope const(char)[] variant, bool norwegian, ref Candidates candidates) pure nothrow @nogc
{
    Candidates list;
    defaultList("nb", script, region, variant, list);
    foreach (i; 0 .. list.length)
    {
        const entry = list.items[i];
        if (entry.root)
        {
            candidates.add(entry);
            return;
        }
        const no = Key.of("no", entry.part(1), entry.part(2), entry.part(3));
        candidates.add(norwegian ? no : entry);
        candidates.add(norwegian ? entry : no);
    }
}

/// `CandidateListCache.getDefaultList`.
private void defaultList(scope const(char)[] language, scope const(char)[] script,
        scope const(char)[] region, scope const(char)[] variant, ref Candidates list) pure nothrow @nogc
{
    // Variants, longest first: "a_b_c", "a_b", "a".
    void addVariants(scope const(char)[] script, scope const(char)[] region)
    {
        if (!variant.length)
            return;
        size_t end = variant.length;
        while (true)
        {
            list.add(Key.of(language, script, region, variant[0 .. end]));
            size_t i = end;
            while (i > 0 && variant[i - 1] != '_')
                --i;
            if (i == 0)
                break;
            end = i - 1;
        }
    }

    addVariants(script, region);
    if (region.length)
        list.add(Key.of(language, script, region, null));
    if (script.length)
    {
        list.add(Key.of(language, script, null, null));
        const(char)[] plainRegion = region;
        if (language == "zh" && !region.length)
        {
            if (script == "Hans")
                plainRegion = "CN";
            else if (script == "Hant")
                plainRegion = "TW";
        }
        addVariants(null, plainRegion);
        if (plainRegion.length)
            list.add(Key.of(language, null, plainRegion, null));
    }
    if (language.length)
        list.add(Key.of(language, null, null, null));
    list.add(Key.of(null, null, null, null));
}

/// CLDR's replacement for the language tag of `locale`, as a bundle key, or null. Java matches the whole tag, so
/// a locale with extensions never matches.
private const(char)[] aliasOf(ref immutable BundleIndex index, scope const LocaleId locale) pure nothrow @nogc
{
    const aliasPool = index.aliasPool;
    const aliases = index.aliases;
    if (locale.extensions)
        return null;
    char[maxKey] buffer = void;
    const wanted = languageTag(locale, buffer);
    if (wanted is null)
        return null;
    size_t low;
    size_t high = aliases.length / 2;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const name = pooled(aliasPool, aliases[2 * middle]);
        if (name < wanted)
            low = middle + 1;
        else if (name > wanted)
            high = middle;
        else
            return pooled(aliasPool, aliases[2 * middle + 1]);
    }
    return null;
}

private bool bcp47Variant(scope const(char)[] subtag) pure nothrow @nogc
{
    foreach (c; subtag)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')))
            return false;
    if (subtag.length >= 5 && subtag.length <= 8)
        return true;
    return subtag.length == 4 && subtag[0] >= '0' && subtag[0] <= '9';
}

/// CLDR's irregular parent of a candidate bundle key, or null.
private const(char)[] parentOf(ref immutable BundleIndex index, scope const(char)[] key) pure nothrow @nogc
{
    const parentPool = index.parentPool;
    const parents = index.parents;
    size_t low;
    size_t high = parents.length / 2;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const name = pooled(parentPool, parents[2 * middle]);
        if (name < key)
            low = middle + 1;
        else if (name > key)
            high = middle;
        else
            return pooled(parentPool, parents[2 * middle + 1]);
    }
    return null;
}

/// The index of a bundle locale key among every bundle, or -1.
private ptrdiff_t findBundleKey(ref immutable BundleIndex index, scope const(char)[] key) pure nothrow @nogc
{
    const bundleKeyPool = index.keyPool;
    const bundleKeys = index.keys;
    size_t low;
    size_t high = bundleKeys.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const name = pooled(bundleKeyPool, bundleKeys[middle]);
        if (name < key)
            low = middle + 1;
        else if (name > key)
            high = middle;
        else
            return middle;
    }
    return -1;
}

pragma(inline, false) private ptrdiff_t findKey(ref immutable BundleStore store, scope Text key) pure nothrow @nogc
{
    size_t low;
    size_t high = store.keyRefs.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const name = pooled(store.keyPool, store.keyRefs[middle]);
        if (name < key)
            low = middle + 1;
        else if (name > key)
            high = middle;
        else
            return middle;
    }
    return -1;
}

private ptrdiff_t findEntry(scope const(ushort)[] sorted, ushort wanted) pure nothrow @nogc
{
    size_t low;
    size_t high = sorted.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        if (sorted[middle] < wanted)
            low = middle + 1;
        else if (sorted[middle] > wanted)
            high = middle;
        else
            return middle;
    }
    return -1;
}

private string pooled(string pool, uint reference) pure nothrow @nogc
{
    const start = reference >> 8;
    return pool[start .. start + (reference & 0xFF)];
}

private Text dotted(return ref char[48] buffer, scope Text prefix, scope Text type) pure nothrow @nogc
{
    if (prefix.length + 1 + type.length > buffer.length)
        return null;
    buffer[0 .. prefix.length] = prefix[];
    buffer[prefix.length] = '.';
    buffer[prefix.length + 1 .. prefix.length + 1 + type.length] = type[];
    return buffer[0 .. prefix.length + 1 + type.length];
}

unittest
{
    char[2] buffer;
    assert(regionOverride("gbzzzz", buffer) == "GB");
    assert(regionOverride("GBZZZZ", buffer) == "GB");
    assert(regionOverride("gb", buffer) is null);
    assert(regionOverride("g1zzzz", buffer) is null);
    assert(regionOverride("gbzzzy", buffer) is null);

    // The java.base set: root and English only, every other locale from root, as Java without jdk.localedata.
    assert(activeTables() is null);
    auto root = LocaleId();
    assert(numberBundle(root).bundleKey == "___");
    assert(decimalFormatSymbolsData(root, null)[0] == ".");
    assert(numberBundle(LocaleId("en", null, "IN")).bundleKey == "en___");
    auto french = LocaleId("fr", null, "FR");
    assert(numberBundle(french).bundleKey == "___");
    assert(dateBundle(french).status == LookupStatus.found);
    assert(currencySymbol(french, "USD").text == "US$");
    // The format services use COMPAT for a locale whose toString() is empty.
    assert(formatAdapterIsCompat(LocaleId(null, "Latn")));
    assert(decimalFormatSymbolsData(LocaleId(null, "Latn"), null)[10] == "\uFFFD");
    // Java's available locales without jdk.localedata: root, en, en_US, en_US_POSIX and en_US_#Latn.
    const all = availableLocaleTags();
    assert(all.length == 5 && all[0] == "en" && all[4] == "und");
}
