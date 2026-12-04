// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/*
 * Copyright (c) 2012, 2023, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

/*
 * (C) Copyright Taligent, Inc. 1996, 1997 - All Rights Reserved
 * (C) Copyright IBM Corp. 1996 - 1998 - All Rights Reserved
 *
 * The original version of this source code and documentation
 * is copyrighted and owned by Taligent, Inc., a wholly-owned
 * subsidiary of IBM. These materials are provided under terms
 * of a License Agreement between Taligent and Sun. This technology
 * is protected by multiple US and International patents.
 *
 * This notice and attribution to Taligent may not be removed.
 * Taligent is a registered trademark of Taligent, Inc.
 *
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/sun/util/locale/provider/LocaleResources.java,
// DateFormatProviderImpl.java and CalendarProviderImpl.java (with java/util/Calendar.java's createCalendar and
// Calendar.Builder.build). Modified by the Flint authors.
/++
The `DateFormat` style patterns over the locale provider engine: what `DateFormat.getTimeInstance`,
`getDateInstance` and `getDateTimeInstance` apply to the `SimpleDateFormat` they return.

`dateTimePattern` is `DateFormatProviderImpl.getInstance`'s pattern: the locale's `rg` region override, the type
of the calendar `Calendar.getInstance` makes for that locale, and `LocaleResources.getDateTimePattern` over the
date bundles of the format adapter (`formatDateBundle`). `dateTimePatternIn` is `getDateTimePattern` over any
date bundle chain, for callers that pick the adapter themselves (`new SimpleDateFormat()` reads the CLDR
adapter's `dateBundle`).

The bundles keep the Gregorian keys and the `buddhist.` and `japanese.` pattern keys, the two other calendars
`Calendar.getInstance` makes, so a Buddhist or Japanese calendar gets Java's patterns too. Results are GC strings.
A chain that reaches a bundle Flint does not keep (only root and English dates) throws
`UnsupportedOperationException` (D-JDK-11).
+/
module flint.java.util.internal.locale.patterns;

import flint.java.util.internal.locale.provider : BundleRef, CommonData, LocaleId, LocaleStrings, LookupStatus;
import flint.java.util.locale : Locale;

@safe:

/// `DateFormat.FULL`, `LONG`, `MEDIUM` and `SHORT`; -1 asks for no date or no time.
enum int fullStyle = 0;
enum int longStyle = 1; /// ditto
enum int mediumStyle = 2; /// ditto
enum int shortStyle = 3; /// ditto

/++
`DateFormatProviderImpl.getInstance(dateStyle, timeStyle, locale)`'s pattern: the date-time pattern of
`timeStyle` and `dateStyle` (`DateFormat.FULL` 0 to `SHORT` 3, -1 for none) for `locale`, after its region
override, in the calendar of that locale.

Root and English in the Gregorian calendar read no table (`formatCommonData`). Throws `IllegalArgumentException`
when both styles are -1, and `UnsupportedOperationException` for a locale whose date bundles Flint does not keep or
whose region override changes the adapter `DateFormat` picked (D-JDK-11).
+/
string dateTimePattern(int timeStyle, int dateStyle, const Locale locale)
in (timeStyle >= -1 && timeStyle <= shortStyle && dateStyle >= -1 && dateStyle <= shortStyle)
{
    import flint.java.util.internal.locale.provider : formatAdapterIsCompat, formatDateBundle;

    char[2] buffer;
    const region = overrideRegion(locale, buffer);
    scope id = LocaleId.of(locale);
    if (region !is null)
    {
        // DateFormat picks the adapter for the locale itself, and the provider reads that adapter's bundles for
        // the overridden one; formatDateBundle picks the adapter for the overridden locale.
        scope LocaleId overridden = id;
        overridden.region = region;
        if (formatAdapterIsCompat(id) != formatAdapterIsCompat(overridden))
            throw unsupported(locale, "its region override changes the locale provider adapter");
        id.region = region;
    }
    const ca = locale.getUnicodeLocaleType("ca");
    const type = calendarType(ca.isNull ? null : ca.get, id);
    const common = constantData(id, type);
    if (common != CommonData.none)
        return combined!((key, style) => constantPattern(common, key, style))(timeStyle, dateStyle);
    const bundle = formatDateBundle(id);
    if (bundle.status == LookupStatus.unsupported)
        throw unsupported(locale, "only root and English dates are kept");
    const pattern = dateTimePatternIn(bundle, timeStyle, dateStyle, type);
    // A missing resource gives the provider's fallback pattern.
    return pattern is null ? "M/d/yy h:mm a" : pattern;
}

/++
The pattern `new SimpleDateFormat()` applies for `locale`: `getDateTimePattern(timeStyle, dateStyle, calendar)` of
the CLDR adapter (`LocaleProviderAdapter.getResourceBundleBased`) for the locale itself, without its region
override, in the calendar of the locale. Root and English in the Gregorian calendar read no table.
+/
string resourceDateTimePattern(int timeStyle, int dateStyle, const Locale locale)
in (timeStyle >= -1 && timeStyle <= shortStyle && dateStyle >= -1 && dateStyle <= shortStyle)
{
    import flint.java.util.internal.locale.provider : dateBundle;

    scope id = LocaleId.of(locale);
    const type = calendarType(locale);
    const common = constantData(id, type);
    if (common != CommonData.none)
        return combined!((key, style) => constantPattern(common, key, style))(timeStyle, dateStyle);
    const bundle = dateBundle(id);
    if (bundle.status == LookupStatus.unsupported)
        throw unsupported(locale, "only root and English dates are kept");
    const pattern = dateTimePatternIn(bundle, timeStyle, dateStyle, type);
    if (pattern is null)
        throw unsupported(locale, "its bundles have no date-time patterns");
    return pattern;
}

/++
`LocaleResources.getDateTimePattern(timeStyle, dateStyle, cal)` over the date bundle chain `bundle`, for a calendar
of type `calendarType` (`Calendar.getCalendarType()`: `gregory`, `buddhist` or `japanese`): the
`<calendarType>.TimePatterns` and `DatePatterns` entries, else the plain ones, at the style index (a bundle with one
pattern has it for every style), joined by the `DateTimePatterns` entry of the larger style as Java does: `{1} {0}`
and `{0} {1}` directly, any other through `MessageFormat` with its quotes doubled.

Returns null when the chain lacks a key (Java's `MissingResourceException`, which the provider answers with a
fallback pattern). Throws `IllegalArgumentException` when both styles are -1, and `UnsupportedOperationException`
when the chain reaches a bundle Flint does not keep.
+/
string dateTimePatternIn(const BundleRef bundle, int timeStyle, int dateStyle, scope const(char)[] calendarType)
in (timeStyle >= -1 && timeStyle <= shortStyle && dateStyle >= -1 && dateStyle <= shortStyle)
{
    return combined!((key, style) => stylePattern(bundle, key, style, calendarType))(timeStyle, dateStyle);
}

/++
The names `DateFormatSymbols.initializeData` reads for a locale: eras (`Eras`, else `long.Eras`, else
`short.Eras`), month names and abbreviations, weekday names and abbreviations from Sunday (zero-based, unlike
`DateFormatSymbols`'s arrays), and the AM and PM markers. `longEras` is `long.Eras` beside `Eras` (the English era
names), which `SimpleDateFormat` also parses. `kept` is false when Flint does not keep the locale's names (only root
and English); the arrays are then empty.
+/
struct DateNames
{
    bool kept; ///
    const(string)[] eras; ///
    const(string)[] longEras; ///
    const(string)[] months; ///
    const(string)[] shortMonths; ///
    const(string)[] weekdays; ///
    const(string)[] shortWeekdays; ///
    const(string)[] ampms; ///
}

/++
The `DateNames` of `locale`'s format adapter bundles after its `rg` region override, as `DateFormatSymbols` reads
them. Root and English read no table: their names are constants (`formatCommonData`).
+/
DateNames dateNames(const Locale locale)
{
    char[2] buffer;
    const region = overrideRegion(locale, buffer);
    scope id = LocaleId.of(locale);
    if (region !is null)
        id.region = region;
    return dateNames(id);
}

/// CLDR en's `DateNames` (en and en_US), without the engine: a caller that knows its locale is English links no
/// table.
DateNames englishDateNames() pure nothrow @nogc
{
    return DateNames(true, englishEras[], englishLongEras[], monthNames[], shortMonthNames[],
            dayNames[], shortDayNames[], amPmMarkers[]);
}

/// The `DateNames` of the locale `id`, already overridden by its `rg` region.
DateNames dateNames(scope const LocaleId id)
{
    import flint.java.util.internal.locale.provider : formatCommonData, formatDateBundle;

    final switch (formatCommonData(id))
    {
    case CommonData.root:
        return DateNames(true, rootEras[], rootEras[], shortMonthNames[],
                shortMonthNames[], shortDayNames[], shortDayNames[], amPmMarkers[]);
    case CommonData.english:
        return englishDateNames();
    case CommonData.none:
        break;
    }
    const bundle = formatDateBundle(id);
    DateNames names;
    const(string)[] array(string key, size_t limit = size_t.max)
    {
        const value = bundle.get(key);
        if (value.status == LookupStatus.unsupported)
            names.kept = false;
        if (!value.found)
            return null;
        auto result = new string[](value.length < limit ? value.length : limit);
        foreach (i, ref element; result)
            element = value[i];
        return result;
    }

    if (bundle.status != LookupStatus.found)
        return names;
    names.kept = true;
    names.eras = array("Eras");
    if (names.eras !is null)
        names.longEras = array("long.Eras");
    else
        names.eras = names.longEras = bundle.containsKey("long.Eras") ? array("long.Eras") : array("short.Eras");
    names.months = array("MonthNames");
    names.shortMonths = array("MonthAbbreviations");
    names.weekdays = array("DayNames");
    names.shortWeekdays = array("DayAbbreviations");
    // The resource may hold day periods after AM and PM.
    names.ampms = array("AmPmMarkers", 2);
    return names.kept ? names : DateNames.init;
}

/++
`Calendar.getInstance(locale).getCalendarType()` for a locale with Unicode `ca` type `ca` (null when absent):
`CalendarProviderImpl`'s `Calendar.Builder` takes the `ca` type, else Buddhist for Thai Thailand, else Gregorian;
a type the builder does not know falls back to `Calendar.createCalendar`'s Thai and `ja_JP_JP` rules.
+/
string calendarType(scope const(char)[] ca, scope const LocaleId locale) pure nothrow @nogc
{
    const thai = locale.language == "th" && locale.region == "TH";
    if (ca is null)
        return thai ? "buddhist" : "gregory";
    switch (ca)
    {
    case "gregory":
    case "iso8601":
        return "gregory";
    case "buddhist":
        return "buddhist";
    case "japanese":
        return "japanese";
    default:
        if (thai)
            return "buddhist";
        return locale.variant == "JP" && locale.language == "ja" && locale.region == "JP" ? "japanese" : "gregory";
    }
}

/// `calendarType` of a `Locale`.
string calendarType(const Locale locale)
{
    const ca = locale.getUnicodeLocaleType("ca");
    return calendarType(ca.isNull ? null : ca.get, LocaleId.of(locale));
}

// LocaleResources.getDateTimePattern(null, key, styleIndex, calendarType): "<calendarType>.<key>" if the chain
// has it, else "<key>"; one pattern serves every style.
private string stylePattern(const BundleRef bundle, string key, int style, scope const(char)[] calendarType)
{
    LocaleStrings value;
    if (calendarType != "gregory")
        value = bundle.get(calendarType ~ "." ~ key);
    if (!value.found)
        value = bundle.get(key);
    if (value.status == LookupStatus.unsupported)
    {
        import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

        throw new UnsupportedOperationException(
                "Date patterns of " ~ bundle.bundleKey ~ " are not kept (root and English only)");
    }
    if (!value.found)
        return null;
    return value.length > 1 ? value[style] : value[0];
}

// getDateTimePattern over `lookup(key, style)`: the time and date patterns of their styles, joined by the
// DateTimePatterns entry of the larger one; null when a part is missing.
private string combined(alias lookup)(int timeStyle, int dateStyle)
{
    string timePattern;
    string datePattern;
    if (timeStyle >= 0)
        timePattern = lookup("TimePatterns", timeStyle);
    if (dateStyle >= 0)
        datePattern = lookup("DatePatterns", dateStyle);
    if (timeStyle >= 0)
    {
        if (dateStyle < 0)
            return timePattern;
        const pattern = lookup("DateTimePatterns", dateStyle > timeStyle ? dateStyle : timeStyle);
        if (pattern is null || timePattern is null || datePattern is null)
            return null;
        if (pattern == "{1} {0}")
            return datePattern ~ " " ~ timePattern;
        if (pattern == "{0} {1}")
            return timePattern ~ " " ~ datePattern;
        return quotedFormat(pattern, timePattern, datePattern);
    }
    if (dateStyle >= 0)
        return datePattern;
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException("No date or time style specified");
}

// CalendarDataUtility.findRegionOverride: the region of the locale's well-formed rg type, or null.
private const(char)[] overrideRegion(const Locale locale, return ref char[2] buffer)
{
    import flint.java.util.internal.locale.provider : regionOverride;

    const rg = locale.getUnicodeLocaleType("rg");
    return rg.isNull ? null : regionOverride(rg.get, buffer);
}

// The constant data a Gregorian lookup of `id` reads instead of the tables.
private CommonData constantData(scope const LocaleId id, scope const(char)[] calendarType) nothrow @nogc
{
    import flint.java.util.internal.locale.provider : formatCommonData;

    return calendarType == "gregory" ? formatCommonData(id) : CommonData.none;
}

private string constantPattern(CommonData common, string key, int style) pure nothrow @nogc
{
    const root = common == CommonData.root;
    if (key == "DatePatterns")
        return root ? rootDatePatterns[style] : englishDatePatterns[style];
    if (key == "TimePatterns")
        return root ? rootTimePatterns[style] : englishTimePatterns[style];
    return root ? "{1} {0}" : "{1}, {0}";
}

// CLDR root's and en's Gregorian date data (checked against the tables by the tests).
private immutable string[4] rootDatePatterns = ["y MMMM d, EEEE", "y MMMM d", "y MMM d", "y-MM-dd"];
private immutable string[4] rootTimePatterns = ["HH:mm:ss zzzz", "HH:mm:ss z", "HH:mm:ss", "HH:mm"];
private immutable string[4] englishDatePatterns = [
    "EEEE, MMMM d, y", "MMMM d, y", "MMM d, y", "M/d/yy"
];
// en's time patterns put a narrow no-break space (U+202F) before the AM/PM marker.
private immutable string[4] englishTimePatterns = [
    "h:mm:ss\u202Fa zzzz", "h:mm:ss\u202Fa z", "h:mm:ss\u202Fa", "h:mm\u202Fa"
];
private immutable string[2] rootEras = ["BCE", "CE"];
private immutable string[2] englishEras = ["BC", "AD"];
private immutable string[2] englishLongEras = ["Before Christ", "Anno Domini"];
private immutable string[12] monthNames = [
    "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December"
];
private immutable string[12] shortMonthNames = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
];
private immutable string[7] dayNames = [
    "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"
];
private immutable string[7] shortDayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
private immutable string[2] amPmMarkers = ["AM", "PM"];

// MessageFormat.format(pattern.replaceAll("'", "''"), time, date): with every quote doubled, the text outside the
// arguments is literal, {0} is the time pattern and {1} the date pattern.
private string quotedFormat(string pattern, string time, string date)
{
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    string result;
    size_t from;
    for (size_t i; i < pattern.length; ++i)
    {
        if (pattern[i] != '{')
            continue;
        size_t end = i + 1;
        while (end < pattern.length && pattern[end] != '}')
            ++end;
        if (end == pattern.length)
            throw new IllegalArgumentException("Unmatched braces in the pattern.");
        const argument = pattern[i + 1 .. end];
        result ~= pattern[from .. i];
        if (argument == "0")
            result ~= time;
        else if (argument == "1")
            result ~= date;
        else
            throw new IllegalArgumentException("can't parse argument number: " ~ argument);
        from = end + 1;
        i = end;
    }
    return result ~ pattern[from .. $];
}

private Exception unsupported(const Locale locale, string why)
{
    import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

    return new UnsupportedOperationException("Date patterns of " ~ locale.toString() ~ " are not kept: " ~ why);
}

unittest
{
    assert(quotedFormat("{1} 'at' {0}", "h:mm a", "MMM d, y") == "MMM d, y 'at' h:mm a");
    assert(quotedFormat("{1}, {0}", "T", "D") == "D, T");
    assert(calendarType(null, LocaleId("th", null, "TH")) == "buddhist");
    assert(calendarType("gregory", LocaleId("th", null, "TH")) == "gregory");
    assert(calendarType("islamic", LocaleId("th", null, "TH")) == "buddhist");
    assert(calendarType("iso8601", LocaleId("en")) == "gregory");
    assert(calendarType("japanese", LocaleId("en")) == "japanese");
    assert(calendarType(null, LocaleId("ja", null, "JP", "JP")) == "gregory");
    assert(calendarType("", LocaleId("ja", null, "JP", "JP")) == "japanese");
}
