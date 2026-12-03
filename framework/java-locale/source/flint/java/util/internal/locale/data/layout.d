// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The layout of the generated locale tables (tools/GenLocaleData.java), and `LocaleTables`, one data set's tables.

The java.base set (`flint.java.util.internal.locale.data.base`) holds what a Java runtime without the jdk.localedata
module has: the CLDR root and English bundles and the COMPAT root and English ones. The engine uses it unless the
application registers more at composition (locale data is opt-in at composition, D-JDK-12):
- the complete set (`flint.java.locale.all.registerAllLocales()`), every bundle of every language;
- language partitions (`flint.java.locale.languages`, `data.lang.<language>`), each the complete set's bundles of
  one language family, which answer for the locales of that family. A partition holds no root bundle: its stores'
  chains end at the shared root bundle of each category (`data.lang.root`), through `BundleStore.root`.
+/
module flint.java.util.internal.locale.data.layout;

@safe:

/// The concatenation of `parts`, for the tables' string pools (evaluated at compile time).
string joined(scope const string[] parts) pure nothrow
{
    string result;
    foreach (part; parts)
        result ~= part;
    return result;
}

/// One category's resource bundles. A string reference packs a pool offset (high 24 bits) and a byte length (low 8
/// bits); an entry value packs the first string reference index (high 24 bits) and the number of strings (low 8
/// bits).
struct BundleStore
{
    bool plainCandidates; /// A COMPAT (JRE) store: no CLDR aliases or irregular parents in its chains.
    immutable(ushort)[] bundleLocales; /// Sorted indexes into the set's `BundleIndex`.
    /// The parent bundle Java links each bundle to, `rootBundle` for the shared root bundle, or 0xFFFF.
    immutable(ushort)[] bundleParents;
    immutable(uint)[] bundleStarts; /// Entry range of each bundle, plus the end.
    immutable(ushort)[] omittedLocales; /// Sorted indexes of bundles Java has and the store omits.
    string keyPool; ///
    immutable(uint)[] keyRefs; /// Sorted key strings.
    immutable(ushort)[] entryKeys; /// Per bundle, sorted key indexes.
    immutable(uint)[] entryValues; ///
    string valuePool; ///
    immutable(uint)[] valueRefs; ///
    immutable(uint)[] selfStarts; /// Range of each bundle's keys whose value is the key itself, or empty.
    immutable(ushort)[] selfKeys; /// Per bundle, sorted key indexes whose value is the key.
    /// A language partition's store: the store whose one bundle is Java's root bundle of the category, which ends
    /// this store's chains in place of a root bundle of its own; null when the store has its own root bundle or no
    /// chain of the partition's locales reaches root.
    immutable(BundleStore)* root;
}

/// A `BundleStore.bundleParents` entry and chain element for the shared root bundle (`BundleStore.root`).
enum ushort rootBundle = 0xFFFE;

/// A set's bundle locales (`language_Script_REGION_variant`, sorted), CLDR's language aliases (language tag to
/// bundle key) and irregular parents (bundle key to bundle key), as string references into their pools.
struct BundleIndex
{
    string keyPool; ///
    immutable(uint)[] keys; ///
    string aliasPool; ///
    immutable(uint)[] aliases; /// Pairs, sorted by tag.
    string parentPool; ///
    immutable(uint)[] parents; /// Pairs, sorted by child.
}

/// An adapter's language tag set for one category (`JRELocaleProviderAdapter.getLanguageTagSet`), sorted.
struct TagSet
{
    string pool; ///
    immutable(uint)[] tags; ///
}

/++
Java's available-locale lists: `Locale.getAvailableLocales()` (`LocaleServiceProviderPool.getAllAvailableLocales`)
and the format services' pool list (`DecimalFormatSymbols`, `NumberFormat`, `DateFormat`, `DateFormatSymbols` and
`Calendar.getAvailableLocales()`), which holds the same locales in another order. Both keep Java's array order (a
`HashSet`'s, fixed for a runtime). Each locale is a language tag `Locale.forLanguageTag` reads back to it.
+/
struct AvailableLocales
{
    string tagPool; ///
    immutable(uint)[] tags; /// String references, in `Locale.getAvailableLocales()` order.
    immutable(ushort)[] formatOrder; /// The format services' list, as indexes into `tags`.
}

/// One data set: its index, the CLDR and COMPAT stores of each category, the adapters' tag sets and the
/// available-locale lists.
struct LocaleTables
{
    immutable(BundleIndex)* index; ///
    immutable(BundleStore)* numbers; ///
    immutable(BundleStore)* dates; ///
    immutable(BundleStore)* currencySymbols; ///
    immutable(BundleStore)* currencyNames; ///
    immutable(BundleStore)* localeNames; ///
    immutable(BundleStore)* compatNumbers; ///
    immutable(BundleStore)* compatDates; ///
    immutable(BundleStore)* compatCurrencySymbols; ///
    immutable(BundleStore)* compatCurrencyNames; ///
    immutable(BundleStore)* compatLocaleNames; ///
    immutable(TagSet)* cldrTags; ///
    immutable(TagSet)* compatFormatTags; ///
    immutable(TagSet)* compatCurrencyTags; ///
    immutable(TagSet)* compatLocaleNameTags; ///
    /// A language partition: the languages (`Locale.getLanguage()`) whose locales it answers for, sorted; null for a
    /// set that answers for every locale.
    immutable(string)[] languages;
    immutable(AvailableLocales)* available; /// Null for a set without its own lists (the java.base ones apply).
    immutable(BundleStore)* compatCollation; /// CollationData: each Rule key's value indexes `collationTexts`.
    immutable(TagSet)* compatCollationTags; ///
    immutable(string)[] collationTexts; /// The COMPAT adapter's collation rules (OpenJDK's CollationData).
}
