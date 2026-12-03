// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The locale engine's time-zone display names (`TimeZoneNameUtility.getZoneStrings`), opt-in at composition: the
composition root registers them with `flint.java.locale.timezones.registerTimeZoneNames()`, as it registers locale
data (D-JDK-12), and only then are the tables part of the program. Without them `zoneNames` answers null and
`DateFormatSymbols.getZoneStrings` throws as before (D-JDK-14).

The tables are Temurin 21.0.13's zone strings for CLDR root and English, and the COMPAT adapter's (java.base's JRE
TimeZoneNames, which Java uses for the locales it gives that adapter, such as `nn` and `th-TH-TH`). A locale the
java.base data answers for (D-JDK-12) gets the table a runtime without jdk.localedata gives it: the generator lists
the locales of the COMPAT table and the English ones beyond language `en`, every other `en` locale gets English's and
the rest root's. A locale a registered set answers for gets a table only when its names on Temurin's full runtime are
exactly one of them (the generator lists those locales), and null otherwise.
+/
module flint.java.util.internal.locale.zonenames;

import flint.conc.slot : ProcessSlot;
import flint.java.util.internal.locale.provider : answersFromRegisteredSet, LocaleId;

@safe:

/// The registered names: a pool of strings and the tables over it.
struct ZoneNameData
{
    string text; /// Every name and ID, concatenated.
    immutable(uint)[] offsets; /// Name `i` is `text[offsets[i] .. offsets[i + 1]]`.
    immutable(ushort[7])[] english; /// The CLDR English table: rows of seven name indexes.
    immutable(ushort[7])[] root; /// The CLDR root table.
    immutable(ushort[7])[] jre; /// The COMPAT adapter's table.
    immutable(string)[] baseEnglish; /// Sorted keys beyond language `en` with English's names, without locale data.
    immutable(string)[] baseJre; /// Sorted keys with the COMPAT names, without locale data.
    immutable(string)[] completeEnglish; /// Sorted keys with English's names, with locale data registered.
    immutable(string)[] completeRoot; /// Sorted keys with root's names, with locale data registered.
    immutable(string)[] completeJre; /// Sorted keys with the COMPAT names, with locale data registered.
}

// The published names; never changed once published.
private final class Registration
{
    immutable(ZoneNameData)* data;

    this(immutable(ZoneNameData)* data) pure nothrow @nogc
    {
        this.data = data;
    }
}

private shared ProcessSlot!Registration registered;

/// Make `data` the engine's time-zone names; null removes them again (as `registerLocaleTables(null)` restores the
/// java.base set). Call it from the composition root, before any locale-sensitive work.
void registerZoneNames(immutable(ZoneNameData)* data) nothrow
{
    registered.set(data is null ? null : new Registration(data));
}

/// `TimeZoneNameUtility.getZoneStrings(locale)`: fresh rows of `[ID, long standard, short standard, long daylight,
/// short daylight, long generic, short generic]`, or null when no names are registered or `locale`'s are not kept.
string[][] zoneNames(scope const LocaleId locale) nothrow
{
    auto registration = registered.get();
    if (registration is null)
        return null;
    auto data = registration.data;
    char[64] buffer;
    const key = localeKey(locale, buffer);
    if (key is null)
        return null;
    immutable(ushort[7])[] table;
    if (answersFromRegisteredSet(locale))
        table = contains(data.completeEnglish, key) ? data.english : contains(data.completeRoot,
                key) ? data.root : contains(data.completeJre, key) ? data.jre : null;
    else
        table = contains(data.baseJre, key) ? data.jre : locale.language == "en"
            || contains(data.baseEnglish, key) ? data.english : data.root;
    if (table is null)
        return null;
    auto rows = new string[][](table.length);
    foreach (i, ref row; rows)
    {
        row = new string[7];
        foreach (j, index; table[i])
            row[j] = data.text[data.offsets[index] .. data.offsets[index + 1]];
    }
    return rows;
}

// language-script-region-variant, as the generator keys locales; null when it doesn't fit the buffer.
private const(char)[] localeKey(scope const LocaleId locale, return ref char[64] buffer) pure nothrow @nogc
{
    size_t length;
    foreach (i, part; [locale.language, locale.script, locale.region, locale.variant])
    {
        if (length + part.length + 1 > buffer.length)
            return null;
        if (i != 0)
            buffer[length++] = '-';
        buffer[length .. length + part.length] = part[];
        length += part.length;
    }
    return buffer[0 .. length];
}

private bool contains(scope immutable(string)[] sorted, scope const(char)[] key) pure nothrow @nogc
{
    size_t low, high = sorted.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        if (sorted[middle] < key)
            low = middle + 1;
        else if (sorted[middle] > key)
            high = middle;
        else
            return true;
    }
    return false;
}
