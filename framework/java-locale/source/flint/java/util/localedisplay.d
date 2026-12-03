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

// Ported from openjdk 21.0.13, src/java.base/share/classes/java/util/Locale.java (getDisplayLanguage,
// getDisplayScript, getDisplayCountry, getDisplayVariant, getDisplayName, getDisplayString, getDisplayVariantArray,
// getDisplayKeyTypeExtensionString, formatList, getAvailableLocales), with the parts of
// sun/util/locale/provider/LocaleNameProviderImpl.java, java/text/MessageFormat.java and java/text/ChoiceFormat.java
// those methods use.
// Modified by the Flint authors.
/++
`java.util.Locale`'s display names and available locales over the locale provider engine
(`flint.java.util.internal.locale.provider`).

`Locale` is a value struct in flint:java, which sits below this package (jdk-port.md rule 2), so these are free
functions called by UFCS: with `import flint.java.util.localedisplay : getDisplayName;`, `locale.getDisplayName()`
and `locale.getDisplayName(inLocale)` read as in Java, and `getAvailableLocales()` stands for
`Locale.getAvailableLocales()`. The forms without `inLocale` use `Locale.getDefault()` (D-JDK-11).

Names come from Java's `LocaleNameProvider` pool (CLDR, then COMPAT) and the patterns from the CLDR `LocaleNames`
bundles, as in Temurin 21. Locale data is opt-in at composition (D-JDK-12): unregistered, the answers are those of a
Java runtime without the jdk.localedata module; with the complete set registered, a display locale whose names Flint
does not keep (only root and English) throws `UnsupportedOperationException` instead of answering in the wrong
language, and so does a Unicode `tz` extension, whose time-zone names Flint does not keep (D-JDK-13).
+/
module flint.java.util.localedisplay;

import flint.java.util.locale : Locale;
import flint.java.util.internal.locale.provider : LocaleId, LocaleStrings, LookupStatus;

@safe:

/// Java's `getDisplayLanguage()`: the name of the language in the default locale.
string getDisplayLanguage(const Locale locale)
{
    return getDisplayLanguage(locale, Locale.getDefault());
}

/// Java's `getDisplayLanguage(inLocale)`.
string getDisplayLanguage(const Locale locale, const Locale inLocale)
{
    return displayString(locale.getLanguage(), null, inLocale, Display.language);
}

/// Java's `getDisplayScript()`: the name of the script in the default locale.
string getDisplayScript(const Locale locale)
{
    return getDisplayScript(locale, Locale.getDefault());
}

/// Java's `getDisplayScript(inLocale)`.
string getDisplayScript(const Locale locale, const Locale inLocale)
{
    return displayString(locale.getScript(), null, inLocale, Display.script);
}

/// Java's `getDisplayCountry()`: the name of the country in the default locale.
string getDisplayCountry(const Locale locale)
{
    return getDisplayCountry(locale, Locale.getDefault());
}

/// Java's `getDisplayCountry(inLocale)`.
string getDisplayCountry(const Locale locale, const Locale inLocale)
{
    return displayString(locale.getCountry(), null, inLocale, Display.country);
}

/// Java's `getDisplayVariant()`: the name of the variant in the default locale.
string getDisplayVariant(const Locale locale)
{
    return getDisplayVariant(locale, Locale.getDefault());
}

/// Java's `getDisplayVariant(inLocale)`: the names of the variant's subtags as a list.
string getDisplayVariant(const Locale locale, const Locale inLocale)
{
    if (!locale.getVariant().length)
        return "";
    return formatList(displayVariantArray(locale, inLocale), inLocale);
}

/// Java's `getDisplayName()`: the name of the locale in the default locale.
string getDisplayName(const Locale locale)
{
    return getDisplayName(locale, Locale.getDefault());
}

/// Java's `getDisplayName(inLocale)`: the language, script, country, variant and Unicode extension names, the first
/// as the main name and the others as qualifiers, through the display locale's `DisplayNamePattern`.
string getDisplayName(const Locale locale, const Locale inLocale)
{
    const languageName = getDisplayLanguage(locale, inLocale);
    const scriptName = getDisplayScript(locale, inLocale);
    const countryName = getDisplayCountry(locale, inLocale);
    string[] names = displayVariantArray(locale, inLocale);

    // The main name is the language, else the script, else the country; with none of them the display name is the
    // variant's.
    if (!languageName.length && !scriptName.length && !countryName.length)
        return names.length ? formatList(names, inLocale) : "";
    string[] parts;
    foreach (name; [languageName, scriptName, countryName])
        if (name.length)
            parts ~= name;
    parts ~= names;
    appendExtensionNames(locale, inLocale, parts);

    const mainName = parts[0];
    const qualifierNames = parts[1 .. $];
    // Java's MessageFormat arguments: the qualifier count selects the pattern's choice, then the main name and the
    // qualifier list.
    const qualifiers = qualifierNames.length ? formatList(qualifierNames, inLocale) : null;
    const displayNamePattern = bundleName(inLocale, "DisplayNamePattern");
    if (displayNamePattern !is null)
        return messageFormat(displayNamePattern, [null, mainName, qualifiers], qualifierNames.length ? 2 : 1);
    // Without a pattern (a runtime missing its core data), Java's hard-coded form.
    return mainName ~ " (" ~ (qualifiers is null ? "null" : qualifiers) ~ ")";
}

/// Java's `Locale.getAvailableLocales()`: every locale service's locales. Java's order is unspecified and varies
/// between runs; Flint's is by language tag. Without the complete locale set (D-JDK-12) these are java.base's: en,
/// en_US_#Latn, en_US, en_US_POSIX and root.
Locale[] getAvailableLocales()
{
    import flint.java.util.internal.locale.provider : availableLocaleTags;

    const tags = availableLocaleTags();
    auto result = new Locale[tags.length];
    foreach (i, ref locale; result)
        locale = Locale.forLanguageTag(tags[i]);
    return result;
}

private:

/// Java's `DISPLAY_*` kinds: which `LocaleNameProvider` method a lookup goes through.
enum Display
{
    language,
    script,
    country,
    variant,
    extensionKey,
    extensionType,
}

/// `getDisplayString`: the pool's name of `code`, or the code itself when no provider names it. `category` is the
/// Unicode extension key of a type.
string displayString(string code, string category, const Locale inLocale, Display kind)
{
    import flint.java.util.internal.locale.provider : localeName;

    if (!code.length)
        return "";
    string key;
    final switch (kind)
    {
    case Display.language:
    case Display.script:
    case Display.country:
        key = code;
        break;
    case Display.variant:
        key = "%%" ~ code;
        break;
    case Display.extensionKey:
        key = "key." ~ code;
        break;
    case Display.extensionType:
        key = "type." ~ category ~ "." ~ code;
        break;
    }
    const name = localeName(LocaleId.of(inLocale), key);
    if (name.status == LookupStatus.unsupported)
        throw unsupported(inLocale);
    if (!name.found)
        return code;
    // LocaleNameProviderImpl answers the code for an extension key or type whose name is its resource key.
    if ((kind == Display.extensionKey || kind == Display.extensionType) && name.text == key)
        return code;
    return name.text;
}

/// `getDisplayVariantArray`: the names of the variant's `_`-separated subtags (StringTokenizer skips empty ones).
string[] displayVariantArray(const Locale locale, const Locale inLocale)
{
    string[] names;
    const variant = locale.getVariant();
    for (size_t start; start < variant.length;)
    {
        size_t end = start;
        while (end < variant.length && variant[end] != '_')
            ++end;
        if (end > start)
            names ~= displayString(variant[start .. end], null, inLocale, Display.variant);
        start = end + 1;
    }
    return names;
}

/// The Unicode extension's attributes, then its keywords, in Java's (sorted, canonical) order.
void appendExtensionNames(const Locale locale, const Locale inLocale, ref string[] names)
{
    const extension = locale.getExtension(Locale.UNICODE_LOCALE_EXTENSION);
    if (extension.isNull)
        return;
    const payload = extension.get;
    size_t position;
    // The attributes: the subtags before the first two-character key.
    while (position < payload.length && subtagEnd(payload, position) - position != 2)
    {
        const end = subtagEnd(payload, position);
        names ~= displayString(payload[position .. end], null, inLocale, Display.extensionKey);
        position = end + 1;
    }
    // Each key and its type, the subtags up to the next key (empty for a typeless key).
    while (position < payload.length)
    {
        const key = payload[position .. position + 2];
        position += 3;
        const typeStart = position < payload.length ? position : payload.length;
        size_t typeEnd = typeStart;
        while (position < payload.length && subtagEnd(payload, position) - position != 2)
        {
            typeEnd = subtagEnd(payload, position);
            position = typeEnd + 1;
        }
        names ~= keyTypeName(key, payload[typeStart .. typeEnd], inLocale);
    }
}

size_t subtagEnd(scope const(char)[] text, size_t start) pure nothrow @nogc
{
    size_t end = start;
    while (end < text.length && text[end] != '-')
        ++end;
    return end;
}

/// `getDisplayKeyTypeExtensionString`: the type's own name, else the key's and the type's through
/// `ListKeyTypePattern`.
string keyTypeName(string key, string type, const Locale inLocale)
{
    const ret = displayString(type, key, inLocale, Display.extensionType);
    if (ret !is null && ret != type)
        return ret;
    // No name for this type: combine the key's name and the type.
    string displayType = type;
    if (key == "cu")
        displayType = currencyName(inLocale, type);
    else if (key == "rg")
    {
        import flint.java.util.internal.locale.provider : regionOverride;

        // A region code and "zzzz" (not a UN M.49 code).
        char[2] buffer;
        const region = regionOverride(type, buffer);
        if (region !is null)
            displayType = bundleName(inLocale, region);
    }
    else if (key == "tz" && type.length)
        throw unsupportedTimeZone(inLocale);
    return messageFormat(bundleName(inLocale, "ListKeyTypePattern"), [
        displayString(key, null, inLocale, Display.extensionKey), displayType is null ? type : displayType
    ]);
}

/// `formatList`: the names reduced pairwise through `ListCompositionPattern`, skipping empty ones. The pattern is
/// read only for two names or more, the only lists it changes.
string formatList(scope const string[] names, const Locale inLocale)
{
    if (names.length < 2)
        return names.length ? names[0] : "";
    const pattern = bundleName(inLocale, "ListCompositionPattern");
    if (pattern is null)
    {
        // No list pattern: the names joined with ','.
        string joined = names[0];
        foreach (name; names[1 .. $])
            joined ~= "," ~ name;
        return joined;
    }
    string result = "";
    foreach (name; names)
    {
        if (!result.length)
            result = name;
        else if (name.length)
            result = messageFormat(pattern, [result, name]);
    }
    return result;
}

/// `LocaleResources.getLocaleName` of the CLDR adapter (`LocaleProviderAdapter.getResourceBundleBased()`): the
/// value of `key` in the display locale's CLDR `LocaleNames` chain, or null.
string bundleName(const Locale inLocale, scope const(char)[] key)
{
    import flint.java.util.internal.locale.provider : localeNameBundle;

    return found(localeNameBundle(LocaleId.of(inLocale)).get(key), inLocale);
}

/// `LocaleResources.getCurrencyName` of the CLDR adapter, for the lower-case `code`, or null.
string currencyName(const Locale inLocale, string code)
{
    import flint.java.util.internal.locale.provider : currencyNameBundle;

    char[] lower = code.dup;
    foreach (ref c; lower)
        if (c >= 'A' && c <= 'Z')
            c |= 0x20;
    return found(currencyNameBundle(LocaleId.of(inLocale)).get(lower), inLocale);
}

string found(const LocaleStrings value, const Locale inLocale)
{
    if (value.status == LookupStatus.unsupported)
        throw unsupported(inLocale);
    return value.found ? value.text : null;
}

Exception unsupported(const Locale inLocale)
{
    import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

    return new UnsupportedOperationException(
            "Locale display names in " ~ inLocale.toString() ~ " are not kept (root and English only)");
}

Exception unsupportedTimeZone(const Locale inLocale)
{
    import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

    return new UnsupportedOperationException(
            "Time-zone display names (a Unicode tz extension) in " ~ inLocale.toString() ~ " are not kept");
}

// ---------------------------------------------------------------------------------------------------------------
// MessageFormat.format(pattern, arguments) for the LocaleNames patterns: literal text with '' and quoted runs,
// {n} string arguments, and {n,choice,...} (ChoiceFormat), whose chosen text MessageFormat formats again with the
// same arguments when it holds a brace.

/// `pattern` with `arguments`; `selector` is the number a choice argument formats.
string messageFormat(string pattern, scope const string[] arguments, int selector = 0)
{
    string result;
    bool inQuote;
    for (size_t i; i < pattern.length; ++i)
    {
        const c = pattern[i];
        if (c == '\'')
        {
            if (i + 1 < pattern.length && pattern[i + 1] == '\'')
            {
                result ~= '\'';
                ++i;
            }
            else
                inQuote = !inQuote;
        }
        else if (c == '{' && !inQuote)
        {
            const end = argumentEnd(pattern, i + 1);
            result ~= argument(pattern[i + 1 .. end], arguments, selector);
            i = end;
        }
        else
            result ~= c;
    }
    return result;
}

/// The index of the brace that closes the argument starting at `start` (quotes and nested braces skipped).
size_t argumentEnd(string pattern, size_t start)
{
    size_t depth;
    bool inQuote;
    foreach (i; start .. pattern.length)
    {
        const c = pattern[i];
        if (inQuote)
            inQuote = c != '\'';
        else if (c == '\'')
            inQuote = true;
        else if (c == '{')
            ++depth;
        else if (c == '}')
        {
            if (!depth)
                return i;
            --depth;
        }
    }
    return pattern.length;
}

/// One argument: `n` or `n,choice,subpattern`.
string argument(string text, scope const string[] arguments, int selector)
{
    size_t comma;
    while (comma < text.length && text[comma] != ',')
        ++comma;
    size_t index;
    foreach (c; text[0 .. comma])
        index = index * 10 + (c - '0');
    if (comma == text.length)
    {
        if (index >= arguments.length)
            return "{" ~ text ~ "}";
        return arguments[index] is null ? "null" : arguments[index];
    }
    size_t typeEnd = comma + 1;
    while (typeEnd < text.length && text[typeEnd] != ',')
        ++typeEnd;
    assert(text[comma + 1 .. typeEnd] == "choice", text);
    const chosen = choice(typeEnd < text.length ? text[typeEnd + 1 .. $] : "", selector);
    foreach (c; chosen)
        if (c == '{')
            return messageFormat(chosen, arguments, selector);
    return chosen;
}

/// `ChoiceFormat.format(selector)` of `pattern`: the text of the last limit not above `selector`, else the first.
string choice(string pattern, int selector)
{
    string chosen;
    bool any;
    string text;
    long limit;
    bool strict;
    bool inLimit = true;
    bool inQuote;
    string limitText;

    void close()
    {
        long value;
        bool negative;
        foreach (i, c; limitText)
            if (i == 0 && c == '-')
                negative = true;
            else
                value = value * 10 + (c - '0');
        limit = negative ? -value : value;
        if (!any || (strict ? selector > limit : selector >= limit))
            chosen = text;
        any = true;
    }

    for (size_t i; i < pattern.length; ++i)
    {
        const c = pattern[i];
        if (c == '\'')
        {
            if (i + 1 < pattern.length && pattern[i + 1] == '\'')
            {
                (inLimit ? limitText : text) ~= '\'';
                ++i;
            }
            else
                inQuote = !inQuote;
        }
        else if (inQuote)
            (inLimit ? limitText : text) ~= c;
        else if (inLimit && (c == '#' || c == '<'))
        {
            strict = c == '<';
            inLimit = false;
        }
        else if (c == '|')
        {
            close();
            text = limitText = null;
            inLimit = true;
        }
        else
            (inLimit ? limitText : text) ~= c;
    }
    if (!inLimit)
        close();
    return chosen is null ? "" : chosen;
}

unittest
{
    // MessageFormat's quoting and ChoiceFormat's limits, beyond what the LocaleNames patterns use.
    assert(messageFormat("'{0}' {0}, ''{1}''", ["a", "b"]) == "{0} a, 'b'");
    assert(messageFormat("{0} {2}", ["a", null]) == "a {2}");
    assert(messageFormat("{1}", ["a", null]) == "null");
    // Java 21: ChoiceFormat reads '' as a quote, so MessageFormat formats "one '{1}'" again.
    const pattern = "{0,choice,-1#negative|0#none|1#one ''{1}''|1<many {1}}";
    assert(messageFormat(pattern, [null, "x"], -5) == "negative");
    assert(messageFormat(pattern, [null, "x"], 0) == "none");
    assert(messageFormat(pattern, [null, "x"], 1) == "one {1}");
    assert(messageFormat(pattern, [null, "x"], 2) == "many x");
}
