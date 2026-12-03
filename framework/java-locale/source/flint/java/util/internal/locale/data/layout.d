// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The layout of the generated locale tables (tools/GenLocaleData.java), and `LocaleTables`, one data set's tables.

Two sets exist. The java.base set (`flint.java.util.internal.locale.data.base`) holds what a Java runtime without
the jdk.localedata module has: the CLDR root and English bundles and the COMPAT root and English ones. The engine
uses it unless the application registers the complete set at composition, by calling
`flint.java.locale.all.registerAllLocales()` in its composition root (locale data is opt-in at composition,
D-JDK-12).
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
    immutable(ushort)[] bundleParents; /// The parent bundle Java links each bundle to, or 0xFFFF.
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
}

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

/// One data set: its index, the CLDR and COMPAT stores of each category, and the adapters' tag sets.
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
}
