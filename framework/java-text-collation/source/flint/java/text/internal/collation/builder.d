/*
 * Copyright (c) 1999, 2022, Oracle and/or its affiliates. All rights reserved.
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
 * (C) Copyright IBM Corp. 1996-1998 - All Rights Reserved
 *
 *   The original version of this source code and documentation is copyrighted
 * and owned by Taligent, Inc., a wholly-owned subsidiary of IBM. These
 * materials are provided under terms of a License Agreement between Taligent
 * and Sun. This technology is protected by multiple US and International
 * patents. This notice and attribution to Taligent may not be removed.
 *   Taligent is a registered trademark of Taligent, Inc.
 *
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/RBTableBuilder.java, MergeCollation.java,
// PatternEntry.java
// Modified by the Flint authors: the builder reports a malformed rule as a `BuildFailure` (the caller throws
// Java's exception), and strings are UTF-16 slices.

/++
`RBTableBuilder`: parses collation rules (`PatternEntry.Parser`), merges them into one ordering (`MergeCollation`)
and builds the `CollationTables` a `RuleBasedCollator` compares with. Allocates; never throws.
+/
module flint.java.text.internal.collation.builder;

import flint.java.text.internal.collation.normalizer : ComposedChars, canonicalDecomposeWithSingleQuotation;
import flint.java.text.internal.collation.tables : CollationTables, EntryPair, UCompactIntArray,
    contractCharIndex, expandCharIndex, getEntry, primaryOrderMask, secondaryDifferenceOnly, unmapped;

@safe:

/// The exception Java throws for rules that do not build.
enum FailureKind : ubyte
{
    none, ///
    parse, /// `ParseException(message, offset)`
    arrayIndex, /// `ArrayIndexOutOfBoundsException(message)`: the rule normalization's scan overran its array.
    stringIndex, /// `StringIndexOutOfBoundsException(message)`: a quote ends the rules.
}

/// Why the rules did not build.
struct BuildFailure
{
    FailureKind kind; ///
    string message; ///
    int offset; ///

    /// Whether the build failed.
    bool failed() const pure nothrow @nogc
    {
        return kind != FailureKind.none;
    }
}

/// `Collator.PRIMARY` and the other strengths, and `PatternEntry`'s two pseudo strengths.
enum : int
{
    primary = 0, ///
    secondary = 1, ///
    tertiary = 2, ///
    identical = 3, ///
    reset = -2, /// `PatternEntry.RESET`
    unset = -1, /// `PatternEntry.UNSET`
}

/// `new RBCollationTables(rules, decmp)`: the tables of `rules`, or null with `failure` set.
CollationTables buildTables(const(wchar)[] rules, ref BuildFailure failure) pure nothrow
{
    auto tables = new CollationTables;
    tables.rules = rules.idup;
    TableBuilder builder;
    if (!builder.build(rules, tables, failure))
        return null;
    return tables;
}

// ---------------------------------------------------------------------------------------------------------------
// PatternEntry

/// `PatternEntry`: one rule item: its strength, characters and expansion.
final class PatternEntry
{
    int strength = unset; ///
    wchar[] chars; ///
    wchar[] extension; ///

    ///
    this(int strength, const(wchar)[] chars, const(wchar)[] extension) pure nothrow
    {
        this.strength = strength;
        this.chars = chars.dup;
        this.extension = extension.length > 0 ? extension.dup : null;
    }

    /// `toString()`.
    wchar[] text() const pure nothrow
    {
        wchar[] result;
        addToBuilder(result, true, false, null);
        return result;
    }

    /// `addToBuilder`.
    void addToBuilder(ref wchar[] output, bool extended, bool showSpace, const PatternEntry last) const pure nothrow
    {
        if (showSpace && output.length > 0)
        {
            if (strength == primary || last !is null)
                output ~= '\n';
            else
                output ~= ' ';
        }
        if (last !is null)
        {
            output ~= '&';
            if (showSpace)
                output ~= ' ';
            appendQuoted(last.chars, output);
            appendQuoted(extension, output);
            if (showSpace)
                output ~= ' ';
        }
        switch (strength)
        {
        case identical:
            output ~= '=';
            break;
        case tertiary:
            output ~= ',';
            break;
        case secondary:
            output ~= ';';
            break;
        case primary:
            output ~= '<';
            break;
        case reset:
            output ~= '&';
            break;
        default:
            output ~= '?';
            break;
        }
        if (showSpace)
            output ~= ' ';
        appendQuoted(chars, output);
        if (extended && extension.length)
        {
            output ~= '/';
            appendQuoted(extension, output);
        }
    }

    private static void appendQuoted(scope const(wchar)[] chars, ref wchar[] toAddTo) pure nothrow
    {
        bool inQuote = false;
        const ch = chars[0];
        if (isSpaceChar(ch) || isSpecialChar(ch))
        {
            inQuote = true;
            toAddTo ~= '\'';
        }
        else
        {
            switch (ch)
            {
            case 0x0010:
            case '\f':
            case '\r':
            case '\t':
            case '\n':
            case '@':
            case '\'':
                inQuote = true;
                toAddTo ~= '\'';
                break;
            default:
                break;
            }
        }
        toAddTo ~= chars;
        if (inQuote)
            toAddTo ~= '\'';
    }
}

/// `PatternEntry.isSpecialChar`.
bool isSpecialChar(wchar ch) pure nothrow @nogc
{
    return ch == 0x0020 || (ch <= 0x002F && ch >= 0x0022) || (ch <= 0x003F && ch >= 0x003A)
        || (ch <= 0x0060 && ch >= 0x005B) || (ch <= 0x007E && ch >= 0x007B);
}

/// `Character.isSpaceChar` (Unicode 15.0's Zs, Zl and Zp).
private bool isSpaceChar(wchar ch) pure nothrow @nogc
{
    return ch == 0x0020 || ch == 0x00A0 || ch == 0x1680 || (ch >= 0x2000 && ch <= 0x200A) || ch == 0x2028
        || ch == 0x2029 || ch == 0x202F || ch == 0x205F || ch == 0x3000;
}

/// `PatternEntry.Parser`.
struct Parser
{
    private const(wchar)[] pattern;
    private int i;
    private wchar[] newChars;
    private wchar[] newExtension;

    ///
    this(const(wchar)[] pattern) pure nothrow @nogc
    {
        this.pattern = pattern;
    }

    /// The next entry, or null at the end or on a malformed rule (`failure` set).
    PatternEntry next(ref BuildFailure failure) pure nothrow
    {
        int newStrength = unset;
        newChars = newChars[0 .. 0];
        newExtension = newExtension[0 .. 0];
        bool inChars = true;
        bool inQuote = false;
        mainLoop: while (i < pattern.length)
        {
            wchar ch = pattern[i];
            if (inQuote)
            {
                if (ch == '\'')
                    inQuote = false;
                else
                    append(ch, inChars);
            }
            else
                switch (ch)
            {
            case '=':
                if (newStrength != unset)
                    break mainLoop;
                newStrength = identical;
                break;
            case ',':
                if (newStrength != unset)
                    break mainLoop;
                newStrength = tertiary;
                break;
            case ';':
                if (newStrength != unset)
                    break mainLoop;
                newStrength = secondary;
                break;
            case '<':
                if (newStrength != unset)
                    break mainLoop;
                newStrength = primary;
                break;
            case '&':
                if (newStrength != unset)
                    break mainLoop;
                newStrength = reset;
                break;
            case '\t':
            case '\n':
            case '\f':
            case '\r':
            case ' ':
                break;
            case '/':
                inChars = false;
                break;
            case '\'':
                inQuote = true;
                if (++i >= pattern.length)
                {
                    failure = BuildFailure(FailureKind.stringIndex, outOfBounds(i, pattern.length), 0);
                    return null;
                }
                ch = pattern[i];
                append(ch, inChars);
                break;
            default:
                if (newStrength == unset)
                {
                    failure = BuildFailure(FailureKind.parse,
                            utf8(cast(const(wchar)[]) "missing char (=,;<&) : "w ~ excerpt()), i);
                    return null;
                }
                if (isSpecialChar(ch) && !inQuote)
                {
                    failure = BuildFailure(FailureKind.parse, "Unquoted punctuation character : " ~ hex(ch), i);
                    return null;
                }
                if (inChars)
                    newChars ~= ch;
                else
                    newExtension ~= ch;
                break;
            }
            i++;
        }
        if (newStrength == unset)
            return null;
        if (newChars.length == 0)
        {
            failure = BuildFailure(FailureKind.parse,
                    utf8(cast(const(wchar)[]) "missing chars (=,;<&): "w ~ excerpt()), i);
            return null;
        }
        return new PatternEntry(newStrength, newChars, newExtension);
    }

    private void append(wchar ch, bool inChars) pure nothrow
    {
        if (newChars.length == 0)
            newChars ~= ch;
        else if (inChars)
            newChars ~= ch;
        else
            newExtension ~= ch;
    }

    private const(wchar)[] excerpt() const pure nothrow @nogc
    {
        const end = i + 10 < pattern.length ? i + 10 : pattern.length;
        return pattern[i .. end];
    }
}

// ---------------------------------------------------------------------------------------------------------------
// MergeCollation

/// `MergeCollation`: the rule entries merged into one ordered list.
struct MergeCollation
{
    /// The entries, in order.
    PatternEntry[] patterns;
    private PatternEntry saveEntry;
    private PatternEntry lastEntry;
    private wchar[] excess;
    private ubyte[8192] statusArray;
    private enum ubyte bitArrayMask = 0x1;
    private enum bytePower = 3;
    private enum byteMask = (1 << bytePower) - 1;

    /// `setPattern`: false with `failure` set on a malformed rule.
    bool setPattern(const(wchar)[] pattern, ref BuildFailure failure) pure nothrow
    {
        patterns = null;
        auto parser = Parser(pattern);
        for (auto entry = parser.next(failure); entry !is null; entry = parser.next(failure))
            if (!fixEntry(entry, failure))
                return false;
        return !failure.failed;
    }

    private ptrdiff_t lastIndexOf(const PatternEntry entry) const pure nothrow @nogc
    {
        foreach_reverse (i, e; patterns)
            if (e.chars == entry.chars)
                return i;
        return -1;
    }

    private void insert(size_t index, PatternEntry entry) pure nothrow
    {
        patterns ~= null;
        foreach_reverse (i; index + 1 .. patterns.length)
            patterns[i] = patterns[i - 1];
        patterns[index] = entry;
    }

    private void remove(size_t index) pure nothrow @nogc
    {
        foreach (i; index + 1 .. patterns.length)
            patterns[i - 1] = patterns[i];
        patterns = patterns[0 .. $ - 1];
    }

    private bool fixEntry(PatternEntry newEntry, ref BuildFailure failure) pure nothrow
    {
        if (lastEntry !is null && newEntry.chars == lastEntry.chars && newEntry.extension == lastEntry.extension)
        {
            if (newEntry.strength != identical && newEntry.strength != reset)
            {
                const(wchar)[] message = "The entries "w ~ lastEntry.text() ~ " and "w ~ newEntry.text();
                message ~= " are adjacent in the rules, but have conflicting strengths: "w;
                message ~= "A character can't be unequal to itself."w;
                failure = BuildFailure(FailureKind.parse, utf8(message), -1);
                return false;
            }
            return true;
        }
        bool changeLastEntry = true;
        if (newEntry.strength != reset)
        {
            ptrdiff_t oldIndex = -1;
            if (newEntry.chars.length == 1)
            {
                const c = newEntry.chars[0];
                const statusIndex = c >> bytePower;
                const bitClump = statusArray[statusIndex];
                const setBit = cast(ubyte)(bitArrayMask << (c & byteMask));
                if (bitClump != 0 && (bitClump & setBit) != 0)
                    oldIndex = lastIndexOf(newEntry);
                else
                    statusArray[statusIndex] = cast(ubyte)(bitClump | setBit);
            }
            else
                oldIndex = lastIndexOf(newEntry);
            if (oldIndex != -1)
                remove(oldIndex);
            excess = excess[0 .. 0];
            ptrdiff_t lastIndex;
            if (!findLastEntry(lastEntry, excess, lastIndex, failure))
                return false;
            if (excess.length != 0)
            {
                newEntry.extension = excess ~ newEntry.extension;
                if (lastIndex != patterns.length)
                {
                    lastEntry = saveEntry;
                    changeLastEntry = false;
                }
            }
            if (lastIndex == patterns.length)
            {
                patterns ~= newEntry;
                saveEntry = newEntry;
            }
            else
                insert(lastIndex, newEntry);
        }
        if (changeLastEntry)
            lastEntry = newEntry;
        return true;
    }

    private bool findLastEntry(const PatternEntry entry, ref wchar[] excessChars, out ptrdiff_t index,
            ref BuildFailure failure) pure nothrow
    {
        if (entry is null)
        {
            index = 0;
            return true;
        }
        if (entry.strength != reset)
        {
            ptrdiff_t oldIndex = -1;
            if (entry.chars.length == 1)
            {
                const i = entry.chars[0] >> bytePower;
                if ((statusArray[i] & (bitArrayMask << (entry.chars[0] & byteMask))) != 0)
                    oldIndex = lastIndexOf(entry);
            }
            else
                oldIndex = lastIndexOf(entry);
            if (oldIndex == -1)
            {
                failure = BuildFailure(FailureKind.parse,
                        utf8(cast(const(wchar)[]) "couldn't find last entry: "w ~ entry.text()), cast(int) oldIndex);
                return false;
            }
            index = oldIndex + 1;
            return true;
        }
        ptrdiff_t i;
        for (i = cast(ptrdiff_t) patterns.length - 1; i >= 0; --i)
        {
            const e = patterns[i];
            if (e.chars.length <= entry.chars.length && entry.chars[0 .. e.chars.length] == e.chars)
            {
                excessChars ~= entry.chars[e.chars.length .. $];
                break;
            }
        }
        if (i == -1)
        {
            failure = BuildFailure(FailureKind.parse,
                    utf8(cast(const(wchar)[]) "couldn't find: "w ~ entry.text()), cast(int) i);
            return false;
        }
        index = i + 1;
        return true;
    }
}

// ---------------------------------------------------------------------------------------------------------------
// RBTableBuilder

private alias Units = const(wchar)[];

private enum int charIndex = 0x70000000;
private enum int ignorableMask = 0x0000ffff;
private enum int primaryOrderIncrement = 0x00010000;
private enum int secondaryOrderIncrement = 0x00000100;
private enum int tertiaryOrderIncrement = 0x00000001;

private struct TableBuilder
{
    private MergeCollation mPattern;
    private bool isOverIgnore;
    private CollationTables tables;

    bool build(const(wchar)[] pattern, CollationTables target, ref BuildFailure failure) pure nothrow
    {
        if (pattern.length == 0)
        {
            failure = BuildFailure(FailureKind.parse, "Build rules empty.", 0);
            return false;
        }
        tables = target;
        tables.mapping = UCompactIntArray(unmapped);
        auto normalized = canonicalDecomposeWithSingleQuotation(pattern);
        if (normalized.overrun)
        {
            failure = BuildFailure(FailureKind.arrayIndex, outOfBounds(normalized.index, normalized.length), 0);
            return false;
        }
        if (!mPattern.setPattern(normalized.text, failure))
            return false;
        int order = 0;
        foreach (entry; mPattern.patterns)
        {
            if (entry is null)
                continue;
            const(wchar)[] groupChars = entry.chars;
            if (groupChars.length > 1)
            {
                switch (groupChars[$ - 1])
                {
                case '@':
                    tables.frenchSec = true;
                    groupChars = groupChars[0 .. $ - 1];
                    break;
                case '!':
                    tables.seAsianSwapping = true;
                    groupChars = groupChars[0 .. $ - 1];
                    break;
                default:
                    break;
                }
            }
            order = increment(entry.strength, order);
            const expChars = entry.extension;
            if (expChars.length)
                addExpandOrder(groupChars, expChars, order);
            else if (groupChars.length > 1)
            {
                const ch = groupChars[0];
                if (isHighSurrogate(ch) && groupChars.length == 2)
                    addOrder(toCodePoint(ch, groupChars[1]), order);
                else
                    addContractOrder(groupChars, order);
            }
            else
                addOrder(groupChars[0], order);
        }
        addComposedChars();
        commit();
        tables.mapping.compact();
        return true;
    }

    private void addComposedChars() pure nothrow
    {
        ComposedChars iter;
        int c;
        while ((c = iter.next()) != ComposedChars.done)
        {
            if (getCharOrder(c) != unmapped)
                continue;
            const s = iter.decomposition();
            if (s.length == 1)
            {
                const order = getCharOrder(s[0]);
                if (order != unmapped)
                    addOrder(c, order);
                continue;
            }
            else if (s.length == 2)
            {
                const ch0 = s[0];
                if (isHighSurrogate(ch0))
                {
                    const order = getCharOrder(codePointAt(s, 0));
                    if (order != unmapped)
                        addOrder(c, order);
                    continue;
                }
            }
            const contractOrder = getContractOrder(s);
            if (contractOrder != unmapped)
                addOrder(c, contractOrder);
            else
            {
                bool allThere = true;
                foreach (unit; s)
                    if (getCharOrder(unit) == unmapped)
                    {
                        allThere = false;
                        break;
                    }
                if (allThere)
                    addExpandOrder(c, s, unmapped);
            }
        }
    }

    private void commit() pure nothrow @nogc
    {
        foreach (valueList; tables.expandTable)
            foreach (ref order; valueList)
                if (order < expandCharIndex && order > charIndex)
                {
                    const ch = order - charIndex;
                    const realValue = getCharOrder(ch);
                    order = realValue == unmapped ? ignorableMask & ch : realValue;
                }
    }

    private int increment(int aStrength, int lastValue) pure nothrow @nogc
    {
        switch (aStrength)
        {
        case primary:
            lastValue += primaryOrderIncrement;
            lastValue &= primaryOrderMask;
            isOverIgnore = true;
            break;
        case secondary:
            lastValue += secondaryOrderIncrement;
            lastValue &= secondaryDifferenceOnly;
            if (!isOverIgnore)
                tables.maxSecOrder++;
            break;
        case tertiary:
            lastValue += tertiaryOrderIncrement;
            if (!isOverIgnore)
                tables.maxTerOrder++;
            break;
        default:
            break;
        }
        return lastValue;
    }

    private void addOrder(int ch, int anOrder) pure nothrow
    {
        const order = tables.mapping.elementAt(ch);
        if (order >= contractCharIndex)
        {
            wchar[2] keyBuf = void;
            size_t length = 1;
            if (ch >= 0x10000)
            {
                keyBuf[0] = cast(wchar)(0xD800 + ((ch - 0x10000) >> 10));
                keyBuf[1] = cast(wchar)(0xDC00 + ((ch - 0x10000) & 0x3FF));
                length = 2;
            }
            else
                keyBuf[0] = cast(wchar) ch;
            addContractOrder(keyBuf[0 .. length], anOrder);
        }
        else
            tables.mapping.setElementAt(ch, anOrder);
    }

    private void addContractOrder(scope const(wchar)[] groupChars, int anOrder, bool fwd = true) pure nothrow
    {
        const ch = codePointAt(groupChars, 0);
        const entry = tables.mapping.elementAt(ch);
        ptrdiff_t tableIndex = entry - contractCharIndex;
        if (tableIndex < 0)
        {
            // A new contraction list for this base character: its current ordering first.
            tableIndex = tables.contractTable.length;
            tables.contractTable ~= [new EntryPair(groupChars[0 .. ch >= 0x10000 ? 2 : 1].dup, entry)];
            tables.mapping.setElementAt(ch, contractCharIndex + cast(int) tableIndex);
        }
        auto entryTable = tables.contractTable[tableIndex];
        const index = getEntry(entryTable, groupChars, fwd);
        if (index != unmapped)
            entryTable[index].value = anOrder;
        else
        {
            const pair = entryTable[$ - 1];
            if (groupChars.length > pair.entryName.length)
                tables.contractTable[tableIndex] ~= new EntryPair(groupChars.dup, anOrder, fwd);
            else
            {
                auto list = tables.contractTable[tableIndex];
                list ~= list[$ - 1];
                list[$ - 2] = new EntryPair(groupChars.dup, anOrder, fwd);
                tables.contractTable[tableIndex] = list;
            }
        }
        if (fwd && groupChars.length > 1)
        {
            addContractFlags(groupChars);
            addContractOrder(reversed(groupChars), anOrder, false);
        }
    }

    private int getContractOrder(scope const(wchar)[] groupChars) const pure nothrow @nogc
    {
        if (!tables.contractTable.length)
            return unmapped;
        const entryTable = tables.getContractValues(codePointAt(groupChars, 0));
        if (entryTable is null)
            return unmapped;
        const index = getEntry(entryTable, groupChars, true);
        return index != unmapped ? entryTable[index].value : unmapped;
    }

    private int getCharOrder(int ch) const pure nothrow @nogc
    {
        int order = tables.mapping.elementAt(ch);
        if (order >= contractCharIndex)
            order = tables.contractTable[order - contractCharIndex][0].value;
        return order;
    }

    private void addExpandOrder(scope Units contractChars, scope Units expandChars, int anOrder) pure nothrow
    {
        const tableIndex = addExpansion(anOrder, expandChars);
        if (contractChars.length > 1)
        {
            const ch = contractChars[0];
            if (isHighSurrogate(ch) && contractChars.length == 2)
            {
                const ch2 = contractChars[1];
                if (isLowSurrogate(ch2))
                    addOrder(toCodePoint(ch, ch2), tableIndex);
            }
            else
                addContractOrder(contractChars, tableIndex);
        }
        else
            addOrder(contractChars[0], tableIndex);
    }

    private void addExpandOrder(int ch, scope const(wchar)[] expandChars, int anOrder) pure nothrow
    {
        addOrder(ch, addExpansion(anOrder, expandChars));
    }

    private int addExpansion(int anOrder, scope const(wchar)[] expandChars) pure nothrow
    {
        const offset = anOrder == unmapped ? 0 : 1;
        auto valueList = new int[expandChars.length + offset];
        if (offset == 1)
            valueList[0] = anOrder;
        size_t j = offset;
        for (size_t i = 0; i < expandChars.length; i++)
        {
            const ch0 = expandChars[i];
            int ch;
            if (isHighSurrogate(ch0))
            {
                if (++i == expandChars.length || !isLowSurrogate(expandChars[i]))
                    break;
                ch = toCodePoint(ch0, expandChars[i]);
            }
            else
                ch = ch0;
            const mapValue = getCharOrder(ch);
            valueList[j++] = mapValue != unmapped ? mapValue : charIndex + ch;
        }
        if (j < valueList.length)
            valueList = valueList[0 .. j].dup;
        const tableIndex = expandCharIndex + cast(int) tables.expandTable.length;
        tables.expandTable ~= valueList;
        return tableIndex;
    }

    private void addContractFlags(scope const(wchar)[] chars) pure nothrow
    {
        for (size_t i = 0; i < chars.length; i++)
        {
            const c0 = chars[i];
            int c = c0;
            if (isHighSurrogate(c0))
                c = toCodePoint(c0, ++i < chars.length ? chars[i] : 0);
            tables.contractFlags.add(c);
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Helpers

private bool isHighSurrogate(wchar c) pure nothrow @nogc
{
    return c >= 0xD800 && c <= 0xDBFF;
}

private bool isLowSurrogate(wchar c) pure nothrow @nogc
{
    return c >= 0xDC00 && c <= 0xDFFF;
}

private int toCodePoint(wchar high, wchar low) pure nothrow @nogc
{
    return ((high << 10) + low) + (0x10000 - (0xD800 << 10) - 0xDC00);
}

private int codePointAt(scope const(wchar)[] text, size_t i) pure nothrow @nogc
{
    const c = text[i];
    if (isHighSurrogate(c) && i + 1 < text.length && isLowSurrogate(text[i + 1]))
        return toCodePoint(c, text[i + 1]);
    return c;
}

/// `new StringBuilder(text).reverse()`: the units reversed, with valid surrogate pairs kept in order.
private wchar[] reversed(scope const(wchar)[] text) pure nothrow
{
    auto result = new wchar[text.length];
    foreach (i, c; text)
        result[$ - 1 - i] = c;
    for (size_t i = 0; i + 1 < result.length; i++)
        if (isLowSurrogate(result[i]) && isHighSurrogate(result[i + 1]))
        {
            const low = result[i];
            result[i] = result[i + 1];
            result[i + 1] = low;
            i++;
        }
    return result;
}

/// The UTF-8 form of Java's UTF-16 text (a lone surrogate becomes U+FFFD).
string utf8(scope const(wchar)[] text) pure nothrow
{
    char[] result;
    for (size_t i = 0; i < text.length; i++)
    {
        dchar c = text[i];
        if (isHighSurrogate(text[i]) && i + 1 < text.length && isLowSurrogate(text[i + 1]))
            c = toCodePoint(text[i], text[++i]);
        else if (c >= 0xD800 && c <= 0xDFFF)
            c = 0xFFFD;
        if (c < 0x80)
            result ~= cast(char) c;
        else if (c < 0x800)
        {
            result ~= cast(char)(0xC0 | (c >> 6));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
        else if (c < 0x10000)
        {
            result ~= cast(char)(0xE0 | (c >> 12));
            result ~= cast(char)(0x80 | ((c >> 6) & 0x3F));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
        else
        {
            result ~= cast(char)(0xF0 | (c >> 18));
            result ~= cast(char)(0x80 | ((c >> 12) & 0x3F));
            result ~= cast(char)(0x80 | ((c >> 6) & 0x3F));
            result ~= cast(char)(0x80 | (c & 0x3F));
        }
    }
    return result.idup;
}

/// `Integer.toString(ch, 16)`.
private string hex(wchar ch) pure nothrow
{
    char[4] digits = void;
    size_t start = digits.length;
    uint value = ch;
    do
    {
        const d = value & 0xF;
        digits[--start] = cast(char)(d < 10 ? '0' + d : 'a' + d - 10);
        value >>= 4;
    }
    while (value);
    return digits[start .. $].idup;
}

/// Java's `Preconditions.outOfBounds` message for an index check.
private string outOfBounds(size_t index, size_t length) pure nothrow
{
    return "Index " ~ decimal(index) ~ " out of bounds for length " ~ decimal(length);
}

private string decimal(size_t value) pure nothrow
{
    char[20] digits = void;
    size_t start = digits.length;
    do
    {
        digits[--start] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value);
    return digits[start .. $].idup;
}
