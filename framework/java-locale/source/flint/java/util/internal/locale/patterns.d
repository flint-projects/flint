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

import flint.java.util.internal.locale.provider : BundleRef, LocaleId, LocaleStrings, LookupStatus;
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

Throws `IllegalArgumentException` when both styles are -1, and `UnsupportedOperationException` for a locale whose
date bundles Flint does not keep or whose region override changes the adapter `DateFormat` picked (D-JDK-11).
+/
string dateTimePattern(int timeStyle, int dateStyle, const Locale locale)
in (timeStyle >= -1 && timeStyle <= shortStyle && dateStyle >= -1 && dateStyle <= shortStyle)
{
    import flint.java.util.internal.locale.provider : formatAdapterIsCompat, formatDateBundle, regionOverride;

    // CalendarDataUtility.findRegionOverride
    const rg = locale.getUnicodeLocaleType("rg");
    char[2] buffer;
    const region = rg.isNull ? null : regionOverride(rg.get, buffer);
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
    const bundle = formatDateBundle(id);
    if (bundle.status == LookupStatus.unsupported)
        throw unsupported(locale, "only root and English dates are kept");
    const pattern = dateTimePatternIn(bundle, timeStyle, dateStyle, calendarType(ca.isNull ? null : ca.get, id));
    // A missing resource gives the provider's fallback pattern.
    return pattern is null ? "M/d/yy h:mm a" : pattern;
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
    string timePattern;
    string datePattern;
    if (timeStyle >= 0)
        timePattern = stylePattern(bundle, "TimePatterns", timeStyle, calendarType);
    if (dateStyle >= 0)
        datePattern = stylePattern(bundle, "DatePatterns", dateStyle, calendarType);
    if (timeStyle >= 0)
    {
        if (dateStyle < 0)
            return timePattern;
        const dateTimeStyle = dateStyle > timeStyle ? dateStyle : timeStyle;
        const dateTimePattern = stylePattern(bundle, "DateTimePatterns", dateTimeStyle, calendarType);
        return combined(dateTimePattern, timePattern, datePattern);
    }
    if (dateStyle >= 0)
        return datePattern;
    import flint.java.lang.runtimeexception : IllegalArgumentException;

    throw new IllegalArgumentException("No date or time style specified");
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

// The date-time pattern of the DateTimePatterns entry `pattern`, or null when a part is missing.
private string combined(string pattern, string timePattern, string datePattern)
{
    if (pattern is null || timePattern is null || datePattern is null)
        return null;
    if (pattern == "{1} {0}")
        return datePattern ~ " " ~ timePattern;
    if (pattern == "{0} {1}")
        return timePattern ~ " " ~ datePattern;
    return quotedFormat(pattern, timePattern, datePattern);
}

// MessageFormat.format(pattern.replaceAll("'", "''"), time, date): with every quote doubled, the text outside the
// arguments is literal, {0} is the time pattern and {1} the date pattern.
private string quotedFormat(string pattern, string time, string date)
{
    import flint.java.lang.runtimeexception : IllegalArgumentException;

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
