// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/*
 * Copyright (c) 1996, 2023, Oracle and/or its affiliates. All rights reserved.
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
 * (C) Copyright Taligent, Inc. 1996 - All Rights Reserved
 * (C) Copyright IBM Corp. 1996 - All Rights Reserved
 *
 *   The original version of this source code and documentation is copyrighted
 * and owned by Taligent, Inc., a wholly-owned subsidiary of IBM. These
 * materials are provided under terms of a License Agreement between Taligent
 * and Sun. This technology is protected by multiple US and International
 * patents. This notice and attribution to Taligent may not be removed.
 *   Taligent is a registered trademark of Taligent, Inc.
 *
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/
// DateFormatSymbols.java
// Modified by the Flint authors.
/++
`java.text.DateFormatSymbols` over the locale provider engine (flint:java-locale): the era, month, weekday and
AM/PM names and the localized pattern characters a `SimpleDateFormat` formats with.

`initializeData` reads the date bundles of the format adapter for the locale after its `rg` region override, as
Java does. Unregistered, the engine answers as a Java runtime without jdk.localedata (root and English); after
`flint.java.locale.all.registerAllLocales()` it answers for every root and English locale, and throws
`UnsupportedOperationException` for others (D-JDK-12, D-JDK-11). Time zone names are opt-in too (D-JDK-14): after
`flint.java.locale.timezones.registerTimeZoneNames()`, `getZoneStrings`, `equals` and `hashCode` answer as Java's for
the root and English names; without them, or for a locale whose names are not kept, `getZoneStrings` answers what
`setZoneStrings` set and otherwise throws, and `equals` and `hashCode` use the zone strings only as set. Java's
per-locale cache is not kept; each instance reads the immutable tables.
+/
module flint.java.text.dateformatsymbols;

import flint.java.util.locale : Locale;
import flint.java.lang.javaobject : JavaObject;
import flint.engine.aot.any : Any;
import flint.conc.word : ProcessWord;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.text.DateFormatSymbols sha256:af3690b83d3416de669cd814d6e2ccc41a2af031ba6612a84f3055a4c7bba3f6
/// `DateFormatSymbols` is a public class for encapsulating localizable date-time formatting data, such as the names of
/// the months, the names of the days of the week, and the time zone data. `SimpleDateFormat` uses `DateFormatSymbols`
/// to encapsulate this information. Typically you shouldn't use `DateFormatSymbols` directly. Rather, you are
/// encouraged to create a date-time formatter with the `DateFormat` class's factory methods: `getTimeInstance`,
/// `getDateInstance`, or `getDateTimeInstance`. These methods automatically create a `DateFormatSymbols` for the
/// formatter so that you don't have to. After the formatter is created, you may modify its format pattern using the
/// `setPattern` method. For more information about creating formatters using `DateFormat`'s factory methods, see
/// `DateFormat`. If you decide to create a date-time formatter with a specific format pattern for a specific locale,
/// you can do so with: <blockquote> {@snippet lang=java : new SimpleDateFormat(aPattern,
/// DateFormatSymbols.getInstance(aLocale)); } </blockquote> If the locale contains "rg" (region override) <a
/// href="../util/Locale.html#def_locale_extension">Unicode extension</a>, the symbols are overridden for the designated
/// region. `DateFormatSymbols` objects are cloneable. When you obtain a `DateFormatSymbols` object, feel free to modify
/// the date-time formatting data. For instance, you can replace the localized date-time format pattern characters with
/// the ones that you feel easy to remember. Or you can change the representative cities to your favorite ones. New
/// `DateFormatSymbols` subclasses may be added to support `SimpleDateFormat` for date-time formatting for additional
/// locales.
class DateFormatSymbols
{
    mixin JavaObject;

    /// Era strings. For example: "AD" and "BC". An array of 2 strings, indexed by `Calendar.BC` and `Calendar.AD`.
    package string[] eras = null;
    /// Month strings. For example: "January", "February", etc. An array of 13 strings (some calendars have 13 months),
    /// indexed by `Calendar.JANUARY`, `Calendar.FEBRUARY`, etc.
    package string[] months = null;
    /// Short month strings. For example: "Jan", "Feb", etc. An array of 13 strings (some calendars have 13 months),
    /// indexed by `Calendar.JANUARY`, `Calendar.FEBRUARY`, etc.
    package string[] shortMonths = null;
    /// Weekday strings. For example: "Sunday", "Monday", etc. An array of 8 strings, indexed by `Calendar.SUNDAY`,
    /// `Calendar.MONDAY`, etc. The element `weekdays[0]` is ignored.
    package string[] weekdays = null;
    /// Short weekday strings. For example: "Sun", "Mon", etc. An array of 8 strings, indexed by `Calendar.SUNDAY`,
    /// `Calendar.MONDAY`, etc. The element `shortWeekdays[0]` is ignored.
    package string[] shortWeekdays = null;
    /// AM and PM strings. For example: "AM" and "PM". An array of 2 strings, indexed by `Calendar.AM` and
    /// `Calendar.PM`.
    package string[] ampms = null;
    /// Localized names of time zones in this locale. This is a two-dimensional array of strings of size n by m, where m
    /// is at least 5. Each of the n rows is an entry containing the localized names for a single `TimeZone`. Each such
    /// row contains (with `i` ranging from 0..n-1): `zoneStrings[i][0]` - time zone ID `zoneStrings[i][1]` - long name
    /// of zone in standard time `zoneStrings[i][2]` - short name of zone in standard time `zoneStrings[i][3]` - long
    /// name of zone in daylight saving time `zoneStrings[i][4]` - short name of zone in daylight saving time The zone
    /// ID is not localized; it's one of the valid IDs of the `TimeZone` class that are not <a
    /// href="../util/TimeZone.html#CustomID">custom IDs</a>. All other entries are localized names.
    package string[][] zoneStrings = null;
    /// Indicates that zoneStrings is set externally with setZoneStrings() method.
    package bool isZoneStringsSet = false;
    /// Unlocalized date-time pattern characters. For example: 'y', 'd', etc. All locales use the same these unlocalized
    /// pattern characters.
    package enum string patternChars = "GyMdkHmsSEDFwWahKzZYuXL";
    package enum int PATTERN_ERA = 0;
    package enum int PATTERN_YEAR = 1;
    package enum int PATTERN_MONTH = 2;
    package enum int PATTERN_DAY_OF_MONTH = 3;
    package enum int PATTERN_HOUR_OF_DAY1 = 4;
    package enum int PATTERN_HOUR_OF_DAY0 = 5;
    package enum int PATTERN_MINUTE = 6;
    package enum int PATTERN_SECOND = 7;
    package enum int PATTERN_MILLISECOND = 8;
    package enum int PATTERN_DAY_OF_WEEK = 9;
    package enum int PATTERN_DAY_OF_YEAR = 10;
    package enum int PATTERN_DAY_OF_WEEK_IN_MONTH = 11;
    package enum int PATTERN_WEEK_OF_YEAR = 12;
    package enum int PATTERN_WEEK_OF_MONTH = 13;
    package enum int PATTERN_AM_PM = 14;
    package enum int PATTERN_HOUR1 = 15;
    package enum int PATTERN_HOUR0 = 16;
    package enum int PATTERN_ZONE_NAME = 17;
    package enum int PATTERN_ZONE_VALUE = 18;
    package enum int PATTERN_WEEK_YEAR = 19;
    package enum int PATTERN_ISO_DAY_OF_WEEK = 20;
    package enum int PATTERN_ISO_ZONE = 21;
    package enum int PATTERN_MONTH_STANDALONE = 22;
    /// Localized date-time pattern characters. For example, a locale may wish to use 'u' rather than 'y' to represent
    /// years in its date format pattern strings. This string must be exactly 18 characters long, with the index of the
    /// characters described by `DateFormat.ERA_FIELD`, `DateFormat.YEAR_FIELD`, etc. Thus, if the string were "Xz...",
    /// then localized patterns would use 'X' for era and 'z' for year.
    package string localPatternChars = null;
    /// The locale which is used for initializing this DateFormatSymbols object.
    package Locale locale = null;
    private int lastZoneIndex;
    /// Cached hash code
    package shared ProcessWord cachedHashCode;

    /// Construct a DateFormatSymbols object by loading format data from resources for the default `FORMAT` locale. This
    /// constructor can only construct instances for the locales supported by the Java runtime environment, not for
    /// those supported by installed `DateFormatSymbolsProvider` implementations. For full locale coverage, use the
    /// `getInstance` method. This is equivalent to calling
    /// `DateFormatSymbols(Locale.getDefault(Locale.Category.FORMAT))`.
    this()
    {
        // port:body java.text.DateFormatSymbols#<init>()
        // D-JDK-11: Locale.getDefault(), not the FORMAT category default.
        initializeData(Locale.getDefault());
        // port:end-body
    }

    /// Construct a DateFormatSymbols object by loading format data from resources for the given locale. This
    /// constructor can only construct instances for the locales supported by the Java runtime environment, not for
    /// those supported by installed `DateFormatSymbolsProvider` implementations. For full locale coverage, use the
    /// `getInstance` method.
    this(Locale locale)
    {
        // port:body java.text.DateFormatSymbols#<init>(Locale)
        initializeData(locale);
        // port:end-body
    }

    /// Constructs an uninitialized DateFormatSymbols.
    private this(bool flag)
    {
    }

    /// Gets the `DateFormatSymbols` instance for the default locale. This method provides access to `DateFormatSymbols`
    /// instances for locales supported by the Java runtime itself as well as for those supported by installed
    /// `DateFormatSymbolsProvider` implementations. This is equivalent to calling
    /// `getInstance(Locale.getDefault(Locale.Category.FORMAT))`.
    static DateFormatSymbols getInstance()
    {
        // port:body java.text.DateFormatSymbols#getInstance()
        return getInstance(Locale.getDefault());
        // port:end-body
    }

    /// Gets the `DateFormatSymbols` instance for the specified locale. This method provides access to
    /// `DateFormatSymbols` instances for locales supported by the Java runtime itself as well as for those supported by
    /// installed `DateFormatSymbolsProvider` implementations.
    static DateFormatSymbols getInstance(Locale locale)
    {
        // port:body java.text.DateFormatSymbols#getInstance(Locale)
        DateFormatSymbols dfs = getProviderInstance(locale);
        if (dfs !is null)
            return dfs;
        import flint.java.lang.runtimeexception : RuntimeException;

        throw new RuntimeException("DateFormatSymbols instance creation failed.");
        // port:end-body
    }

    /// Returns a DateFormatSymbols provided by a provider or found in the cache. Note that this method returns a cached
    /// instance, not its clone. Therefore, the instance should never be given to an application.
    package static DateFormatSymbols getInstanceRef(Locale locale)
    {
        // port:body java.text.DateFormatSymbols#getInstanceRef(Locale)
        DateFormatSymbols dfs = getProviderInstance(locale);
        if (dfs !is null)
            return dfs;
        import flint.java.lang.runtimeexception : RuntimeException;

        throw new RuntimeException("DateFormatSymbols instance creation failed.");
        // port:end-body
    }

    private static DateFormatSymbols getProviderInstance(Locale locale)
    {
        // port:body java.text.DateFormatSymbols#getProviderInstance(Locale)
        // Both adapters' DateFormatSymbolsProviderImpl.getInstance: initializeData reads the format adapter's bundles.
        return new DateFormatSymbols(locale);
        // port:end-body
    }

    /// Gets era strings. For example: "AD" and "BC".
    string[] getEras()
    {
        // port:body java.text.DateFormatSymbols#getEras()
        return eras.dup;
        // port:end-body
    }

    /// Sets era strings. For example: "AD" and "BC".
    void setEras(string[] newEras)
    {
        // port:body java.text.DateFormatSymbols#setEras(String[])
        eras = newEras.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets month strings. For example: "January", "February", etc. An array with either 12 or 13 elements will be
    /// returned depending on whether or not `Calendar.UNDECIMBER` is supported. Use `Calendar.JANUARY`,
    /// `Calendar.FEBRUARY`, etc. to index the result array. If the language requires different forms for formatting and
    /// stand-alone usages, this method returns month names in the formatting form. For example, the preferred month
    /// name for January in the Czech language is ledna in the formatting form, while it is leden in the stand-alone
    /// form. This method returns `"ledna"` in this case. Refer to the <a
    /// href="http://unicode.org/reports/tr35/#Calendar_Elements"> Calendar Elements in the Unicode Locale Data Markup
    /// Language (LDML) specification</a> for more details.
    string[] getMonths()
    {
        // port:body java.text.DateFormatSymbols#getMonths()
        return months.dup;
        // port:end-body
    }

    /// Sets month strings. For example: "January", "February", etc.
    void setMonths(string[] newMonths)
    {
        // port:body java.text.DateFormatSymbols#setMonths(String[])
        months = newMonths.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets short month strings. For example: "Jan", "Feb", etc. An array with either 12 or 13 elements will be
    /// returned depending on whether or not `Calendar.UNDECIMBER` is supported. Use `Calendar.JANUARY`,
    /// `Calendar.FEBRUARY`, etc. to index the result array. If the language requires different forms for formatting and
    /// stand-alone usages, this method returns short month names in the formatting form. For example, the preferred
    /// abbreviation for January in the Catalan language is de gen. in the formatting form, while it is gen. in the
    /// stand-alone form. This method returns `"de gen."` in this case. Refer to the <a
    /// href="http://unicode.org/reports/tr35/#Calendar_Elements"> Calendar Elements in the Unicode Locale Data Markup
    /// Language (LDML) specification</a> for more details.
    string[] getShortMonths()
    {
        // port:body java.text.DateFormatSymbols#getShortMonths()
        return shortMonths.dup;
        // port:end-body
    }

    /// Sets short month strings. For example: "Jan", "Feb", etc.
    void setShortMonths(string[] newShortMonths)
    {
        // port:body java.text.DateFormatSymbols#setShortMonths(String[])
        shortMonths = newShortMonths.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets weekday strings. For example: "Sunday", "Monday", etc.
    string[] getWeekdays()
    {
        // port:body java.text.DateFormatSymbols#getWeekdays()
        return weekdays.dup;
        // port:end-body
    }

    /// Sets weekday strings. For example: "Sunday", "Monday", etc.
    void setWeekdays(string[] newWeekdays)
    {
        // port:body java.text.DateFormatSymbols#setWeekdays(String[])
        weekdays = newWeekdays.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets short weekday strings. For example: "Sun", "Mon", etc.
    string[] getShortWeekdays()
    {
        // port:body java.text.DateFormatSymbols#getShortWeekdays()
        return shortWeekdays.dup;
        // port:end-body
    }

    /// Sets short weekday strings. For example: "Sun", "Mon", etc.
    void setShortWeekdays(string[] newShortWeekdays)
    {
        // port:body java.text.DateFormatSymbols#setShortWeekdays(String[])
        shortWeekdays = newShortWeekdays.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets ampm strings. For example: "AM" and "PM".
    string[] getAmPmStrings()
    {
        // port:body java.text.DateFormatSymbols#getAmPmStrings()
        return ampms.dup;
        // port:end-body
    }

    /// Sets ampm strings. For example: "AM" and "PM".
    void setAmPmStrings(string[] newAmpms)
    {
        // port:body java.text.DateFormatSymbols#setAmPmStrings(String[])
        ampms = newAmpms.dup;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets time zone strings. Use of this method is discouraged; use `TimeZone.getDisplayName()` instead. The value
    /// returned is a two-dimensional array of strings of size n by m, where m is at least 5. Each of the n rows is an
    /// entry containing the localized names for a single `TimeZone`. Each such row contains (with `i` ranging from
    /// 0..n-1): `zoneStrings[i][0]` - time zone ID `zoneStrings[i][1]` - long name of zone in standard time
    /// `zoneStrings[i][2]` - short name of zone in standard time `zoneStrings[i][3]` - long name of zone in daylight
    /// saving time `zoneStrings[i][4]` - short name of zone in daylight saving time The zone ID is not localized; it's
    /// one of the valid IDs of the `TimeZone` class that are not <a href="../util/TimeZone.html#CustomID">custom
    /// IDs</a>. All other entries are localized names. If a zone does not implement daylight saving time, the daylight
    /// saving time names should not be used. If `setZoneStrings` has been called on this `DateFormatSymbols` instance,
    /// then the strings provided by that call are returned. Otherwise, the returned array contains names provided by
    /// the Java runtime and by installed `TimeZoneNameProvider` implementations.
    string[][] getZoneStrings()
    {
        // port:body java.text.DateFormatSymbols#getZoneStrings()
        return getZoneStringsImpl(true);
        // port:end-body
    }

    /// Sets time zone strings. The argument must be a two-dimensional array of strings of size n by m, where m is at
    /// least 5. Each of the n rows is an entry containing the localized names for a single `TimeZone`. Each such row
    /// contains (with `i` ranging from 0..n-1): `zoneStrings[i][0]` - time zone ID `zoneStrings[i][1]` - long name of
    /// zone in standard time `zoneStrings[i][2]` - short name of zone in standard time `zoneStrings[i][3]` - long name
    /// of zone in daylight saving time `zoneStrings[i][4]` - short name of zone in daylight saving time The zone ID is
    /// not localized; it's one of the valid IDs of the `TimeZone` class that are not <a
    /// href="../util/TimeZone.html#CustomID">custom IDs</a>. All other entries are localized names.
    void setZoneStrings(string[][] newZoneStrings)
    {
        // port:body java.text.DateFormatSymbols#setZoneStrings(String[][])
        string[][] aCopy = new string[][](newZoneStrings.length);
        foreach (i, row; newZoneStrings)
        {
            if (row.length < 5)
            {
                import flint.java.lang.illegalargumentexception : IllegalArgumentException;
                import flint.java.lang.string : decimal;

                throw new IllegalArgumentException(
                        "Row " ~ decimal(i) ~ " of the input array does not have a length of at least 5");
            }
            aCopy[i] = row.dup;
        }
        zoneStrings = aCopy;
        isZoneStringsSet = true;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Gets localized date-time pattern characters. For example: 'u', 't', etc.
    string getLocalPatternChars() const pure nothrow @nogc
    {
        return this.localPatternChars;
    }

    /// Sets localized date-time pattern characters. For example: 'u', 't', etc.
    void setLocalPatternChars(string newLocalPatternChars)
    {
        // port:body java.text.DateFormatSymbols#setLocalPatternChars(String)
        localPatternChars = newLocalPatternChars;
        cachedHashCode.set(0);
        // port:end-body
    }

    /// Overrides Cloneable
    Any clone()
    {
        // port:body java.text.DateFormatSymbols#clone()
        auto other = new DateFormatSymbols(false);
        copyMembers(this, other);
        return Any.of(other);
        // port:end-body
    }

    /// Override hashCode. Generates a hash code for the DateFormatSymbols object.
    int hashCode()
    {
        // port:body java.text.DateFormatSymbols#hashCode()
        import flint.java.lang.string : stringHashCode;

        static int arrayHash(const(string)[] array)
        {
            if (array is null)
                return 0;
            int result = 1;
            foreach (element; array)
                result = 31 * result + stringHashCode(element);
            return result;
        }

        int hashCode = cast(int) cachedHashCode.get(); // volatile (decision 4)
        if (hashCode == 0)
        {
            hashCode = 5;
            hashCode = 11 * hashCode + arrayHash(eras);
            hashCode = 11 * hashCode + arrayHash(months);
            hashCode = 11 * hashCode + arrayHash(shortMonths);
            hashCode = 11 * hashCode + arrayHash(weekdays);
            hashCode = 11 * hashCode + arrayHash(shortWeekdays);
            hashCode = 11 * hashCode + arrayHash(ampms);
            // Arrays.deepHashCode(getZoneStringsWrapper()): the locale's zone names when they are registered,
            // else only those setZoneStrings set; unavailable names hash as null (D-JDK-14).
            if (zoneStrings is null)
            {
                import flint.java.util.internal.locale.provider : LocaleId;
                import flint.java.util.internal.locale.zonenames : zoneNames;

                zoneStrings = zoneNames(LocaleId.of(locale));
            }
            int zones = 0;
            if (zoneStrings !is null)
            {
                zones = 1;
                foreach (row; zoneStrings)
                    zones = 31 * zones + arrayHash(row);
            }
            hashCode = 11 * hashCode + zones;
            hashCode = 11 * hashCode + (localPatternChars is null ? 0 : stringHashCode(localPatternChars));
            if (hashCode != 0)
                cachedHashCode.set(hashCode);
        }
        return hashCode;
        // port:end-body
    }

    /// Override equals
    bool equals(Object other)
    {
        // port:body java.text.DateFormatSymbols#equals(Object)
        if (this is other)
            return true;
        auto that = cast(DateFormatSymbols) other;
        if (that is null || typeid(that) !is typeid(this))
            return false;
        // Arrays.deepEquals(getZoneStringsWrapper(), ...): the locales' zone names when they are registered, else
        // the zone strings as set, unavailable names comparing as null (D-JDK-14).
        foreach (symbols; [this, that])
        {
            if (symbols.zoneStrings is null)
            {
                import flint.java.util.internal.locale.provider : LocaleId;
                import flint.java.util.internal.locale.zonenames : zoneNames;

                symbols.zoneStrings = zoneNames(LocaleId.of(symbols.locale));
            }
        }
        return eras == that.eras && months == that.months && shortMonths == that.shortMonths
            && weekdays == that.weekdays && shortWeekdays == that.shortWeekdays && ampms == that.ampms
            && (zoneStrings is null) == (that.zoneStrings is null)
            && zoneStrings == that.zoneStrings && localPatternChars == that.localPatternChars;
        // port:end-body
    }

    /// Initializes this DateFormatSymbols with the locale data. This method uses a cached DateFormatSymbols instance
    /// for the given locale if available. If there's no cached one, this method creates an uninitialized instance and
    /// populates its fields from the resource bundle for the locale, and caches the instance. Note: zoneStrings isn't
    /// initialized in this method.
    private void initializeData(Locale locale)
    {
        // port:body java.text.DateFormatSymbols#initializeData(Locale)
        import flint.java.util.internal.locale.provider : LocaleId, LookupStatus, formatDateBundle, regionOverride;

        // Java keeps a per-locale cache of the data; Flint reads the immutable tables each time.
        // check for region override
        const rg = locale.getUnicodeLocaleType("rg");
        char[2] buffer;
        const region = rg.isNull ? null : regionOverride(rg.get, buffer);
        scope id = LocaleId.of(locale);
        if (region !is null)
            id.region = region;
        // Initialize the fields from the ResourceBundle for locale.
        const resource = formatDateBundle(id);
        Exception unsupported()
        {
            import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

            // D-JDK-11: the complete set keeps root and English dates.
            return new UnsupportedOperationException("DateFormatSymbols of " ~ locale.toString()
                    ~ " are not kept (root and English dates only)");
        }

        string[] array(string key)
        {
            const value = resource.get(key);
            if (value.status == LookupStatus.unsupported)
                throw unsupported();
            if (!value.found)
            {
                import flint.java.lang.runtimeexception : RuntimeException;

                throw new RuntimeException("Can't find resource for bundle " ~ resource.bundleKey ~ ", key " ~ key);
            }
            auto result = new string[](value.length);
            foreach (i, ref element; result)
                element = value[i];
            return result;
        }

        if (resource.status == LookupStatus.unsupported)
            throw unsupported();
        this.locale = locale;
        // JRE and CLDR use different keys
        // JRE: Eras, short.Eras and narrow.Eras
        // CLDR: long.Eras, Eras and narrow.Eras
        if (resource.containsKey("Eras"))
            eras = array("Eras");
        else if (resource.containsKey("long.Eras"))
            eras = array("long.Eras");
        else if (resource.containsKey("short.Eras"))
            eras = array("short.Eras");
        months = array("MonthNames");
        shortMonths = array("MonthAbbreviations");
        ampms = array("AmPmMarkers");
        // the array in the resource bundle may contain more elements for day periods.
        // Extract only am/pm.
        if (ampms.length > 2)
            ampms = ampms[0 .. 2];
        localPatternChars = array("DateTimePatternChars")[0];
        // Day of week names are stored in a 1-based array.
        weekdays = toOneBasedArray(array("DayNames"));
        shortWeekdays = toOneBasedArray(array("DayAbbreviations"));
        cachedHashCode.set(0);
        // port:end-body
    }

    private static string[] toOneBasedArray(string[] src)
    {
        // port:body java.text.DateFormatSymbols#toOneBasedArray(String[])
        auto dst = new string[](src.length + 1);
        dst[0] = "";
        dst[1 .. $] = src[];
        return dst;
        // port:end-body
    }

    /// Package private: used by SimpleDateFormat Gets the index for the given time zone ID to obtain the time zone
    /// strings for formatting. The time zone ID is just for programmatic lookup. NOT LOCALIZED!!!
    package final int getZoneIndex(string ID)
    {
        // port:body java.text.DateFormatSymbols#getZoneIndex(String)
        string[][] zones = getZoneStringsWrapper();
        foreach (index, row; zones)
        {
            if (ID == row[0])
            {
                lastZoneIndex = cast(int) index;
                return cast(int) index;
            }
        }
        return -1;
        // port:end-body
    }

    /// Wrapper method to the getZoneStrings(), which is called from inside the java.text package and not to mutate the
    /// returned arrays, so that it does not need to create a defensive copy.
    package final string[][] getZoneStringsWrapper()
    {
        // port:body java.text.DateFormatSymbols#getZoneStringsWrapper()
        if (isSubclassObject())
            return getZoneStrings();
        return getZoneStringsImpl(false);
        // port:end-body
    }

    private string[][] getZoneStringsImpl(bool needsCopy)
    {
        // port:body java.text.DateFormatSymbols#getZoneStringsImpl(boolean)
        if (zoneStrings is null)
        {
            // TimeZoneNameUtility.getZoneStrings(locale): the registered names, when they cover the locale (D-JDK-14).
            import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
            import flint.java.util.internal.locale.provider : LocaleId;
            import flint.java.util.internal.locale.zonenames : zoneNames;

            zoneStrings = zoneNames(LocaleId.of(locale));
            if (zoneStrings is null)
                throw new UnsupportedOperationException("Time zone names of " ~ locale.toString()
                        ~ " are not kept; register them (flint.java.locale.timezones) or set them with setZoneStrings");
        }
        if (!needsCopy)
            return zoneStrings;
        string[][] aCopy = new string[][](zoneStrings.length);
        foreach (i, row; zoneStrings)
            aCopy[i] = row.dup;
        return aCopy;
        // port:end-body
    }

    private bool isSubclassObject()
    {
        // port:body java.text.DateFormatSymbols#isSubclassObject()
        return typeid(this) !is typeid(DateFormatSymbols);
        // port:end-body
    }

    /// Clones all the data members from the source DateFormatSymbols to the target DateFormatSymbols.
    private void copyMembers(DateFormatSymbols src, DateFormatSymbols dst)
    {
        // port:body java.text.DateFormatSymbols#copyMembers(DateFormatSymbols,DateFormatSymbols)
        dst.locale = src.locale;
        dst.eras = src.eras.dup;
        dst.months = src.months.dup;
        dst.shortMonths = src.shortMonths.dup;
        dst.weekdays = src.weekdays.dup;
        dst.shortWeekdays = src.shortWeekdays.dup;
        dst.ampms = src.ampms.dup;
        if (src.zoneStrings !is null)
            dst.zoneStrings = src.getZoneStringsImpl(true);
        else
            dst.zoneStrings = null;
        dst.localPatternChars = src.localPatternChars;
        dst.cachedHashCode.set(0);
        // port:end-body
    }

    // port:pending java.text.DateFormatSymbols#cachedInstances: a constant whose initializer is not a literal

    // port:pending java.text.DateFormatSymbols#getAvailableLocales(): the body is not written yet (--strip-pending)

    // port:pending java.text.DateFormatSymbols#writeObject(ObjectOutputStream): type java.io.ObjectOutputStream is excluded (jvm-platform)
}
// port:end
