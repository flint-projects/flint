/*
 * Copyright (c) 1996, 2025, Oracle and/or its affiliates. All rights reserved.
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
 * (C) Copyright Taligent, Inc. 1996-1998 -  All Rights Reserved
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/Collator.java, RuleBasedCollator.java,
// CollationElementIterator.java, RuleBasedCollationKey.java,
// sun/util/locale/provider/CollatorProviderImpl.java (getInstance)
// Modified by the Flint authors: one leaf for the family (Java's classes refer to each other); strings are D
// strings, compared as Java's UTF-16; the locale's tailoring comes from the locale provider engine
// (flint:java-locale, D-JDK-12); FULL_DECOMPOSITION is not supported (D-JDK-15).

/++
The Java types `java.text.Collator`, `java.text.RuleBasedCollator` and `java.text.CollationElementIterator`.

`Collator.getInstance(locale)` gives Java 21's collator: a `RuleBasedCollator` over the root rules
(`CollationRules.DEFAULTRULES`) and the locale's tailoring from the COMPAT adapter's collation data, with
`NO_DECOMPOSITION` and the locale's `ks` and `kk` settings. The tailorings are locale data beyond java.base, so they
apply once the composition root registers the complete locale set (`flint.java.locale.all.registerAllLocales()`);
until then every locale collates with the root rules, as Java without the jdk.localedata module does (D-JDK-12).
+/
module flint.java.text.collator;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.javaobject : JavaObject;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.characteriterator : CharacterIterator;
import flint.java.text.collationkey : CollationKey;
import flint.java.text.internal.collation.builder : BuildFailure, buildTables;
import flint.java.text.internal.collation.normalizer : NormalizedText, NormalizerMode, codePointAt, nfd;
import flint.java.text.internal.collation.tables : CollationTables, EntryPair, contractCharIndex,
    expandCharIndex, primaryDifferenceOnly,
    primaryOrderMask, primaryOrderShift,
    secondaryDifferenceOnly, secondaryOrderMask, secondaryOrderShift, tertiaryOrderMask, unmapped;
import flint.java.text.internal.utf16units : javaCompareTo, javaHashCode, toUtf16, toUtf8;
import flint.java.util.comparator : Comparator;
import flint.java.util.locale : Locale;

@safe:

/++
Locale-sensitive `String` comparison. `getInstance` gives the collator of a locale; `compare` compares two strings
under its rules, and `getCollationKey` gives keys for comparing a string many times. The strength (`PRIMARY` to
`IDENTICAL`) sets which differences count, and the decomposition mode how composed characters are handled.
+/
abstract class Collator : Comparator!string
{
    mixin JavaObject;

    /// Only primary differences (different base letters) are significant.
    enum int PRIMARY = 0;
    /// Secondary differences (accents) and above are significant.
    enum int SECONDARY = 1;
    /// Tertiary differences (case) and above are significant.
    enum int TERTIARY = 2;
    /// All differences are significant.
    enum int IDENTICAL = 3;
    /// Characters are not decomposed: the fastest mode, and the one `getInstance` sets (its rules expand
    /// precomposed characters themselves).
    enum int NO_DECOMPOSITION = 0;
    /// Canonical variants (Unicode NFD) are decomposed before collation.
    enum int CANONICAL_DECOMPOSITION = 1;
    /// Canonical and compatibility variants (NFKD) are decomposed; not supported (D-JDK-15).
    enum int FULL_DECOMPOSITION = 2;

    package enum int LESS = -1;
    package enum int EQUAL = 0;
    package enum int GREATER = 1;

    private int strength = 0;
    private int decmp = 0;

    /// The collator of `Locale.getDefault()` (D-JDK-11: not the FORMAT category default).
    static Collator getInstance()
    {
        return getInstance(Locale.getDefault());
    }

    /++
    The collator of `desiredLocale`: the root rules with the locale's tailoring (once the complete locale set is
    registered), `NO_DECOMPOSITION`, and the strength and decomposition the locale's `ks` (`level1`, `level2`,
    `level3`, `identic`) and `kk` (`true`, `false`) Unicode extension types name. Each call returns a new collator.
    +/
    static Collator getInstance(const Locale desiredLocale)
    {
        import flint.java.util.internal.locale.provider : LocaleId, collationRules;
        import rules = flint.java.text.internal.collation.data.rules;

        const co = desiredLocale.getUnicodeLocaleType("co");
        Locale locale = desiredLocale.clone();
        scope id = LocaleId.of(locale);
        const tailoring = collationRules(id, co.isNull ? null : co.get);
        BuildFailure failure;
        auto tables = buildTables(tailoring.length ? rules.defaultRules ~ toUtf16(tailoring) : rules.defaultRules,
                failure);
        // CollatorProviderImpl: predefined rules that do not parse fall back to the root rules.
        if (tables is null)
            tables = buildTables(rules.defaultRules, failure);
        auto result = new RuleBasedCollator(tables, CANONICAL_DECOMPOSITION);
        result.setDecomposition(NO_DECOMPOSITION);
        const ks = desiredLocale.getUnicodeLocaleType("ks");
        if (!ks.isNull) switch (lowerAscii(ks.get))
        {
        case "level1":
            result.setStrength(PRIMARY);
            break;
        case "level2":
            result.setStrength(SECONDARY);
            break;
        case "level3":
            result.setStrength(TERTIARY);
            break;
        case "identic":
            result.setStrength(IDENTICAL);
            break;
        default:
            break;
        }
        const kk = desiredLocale.getUnicodeLocaleType("kk");
        if (!kk.isNull) switch (lowerAscii(kk.get))
        {
        case "true":
            result.setDecomposition(CANONICAL_DECOMPOSITION);
            break;
        case "false":
            result.setDecomposition(NO_DECOMPOSITION);
            break;
        default:
            break;
        }
        return result;
    }

    /// Compares `source` with `target` under this collator's rules: negative, zero or positive as `source` orders
    /// before, with or after `target`.
    abstract int compare(string source, string target);

    /// The collation key of `source` under this collator's rules. A null string is the empty one (R26).
    abstract CollationKey getCollationKey(string source);

    /// Whether `source` and `target` are equal under this collator's rules.
    bool equals(string source, string target)
    {
        return compare(source, target) == EQUAL;
    }

    /// The strength: the minimum difference considered significant.
    int getStrength() const pure nothrow @nogc
    {
        return strength;
    }

    /// Sets the strength. Throws `IllegalArgumentException` for a value other than the four strengths.
    void setStrength(int newStrength)
    {
        synchronized (this)
        {
            if (newStrength < PRIMARY || newStrength > IDENTICAL)
                throw new IllegalArgumentException("Incorrect comparison level.");
            strength = newStrength;
        }
    }

    /// The decomposition mode.
    int getDecomposition() const pure nothrow @nogc
    {
        return decmp;
    }

    /++
    Sets the decomposition mode. Throws `IllegalArgumentException` for a value other than the three modes, and
    `UnsupportedOperationException` for `FULL_DECOMPOSITION`, whose compatibility decompositions Flint does not keep
    (D-JDK-15).
    +/
    void setDecomposition(int decompositionMode)
    {
        synchronized (this)
        {
            if (decompositionMode != NO_DECOMPOSITION
                    && decompositionMode != CANONICAL_DECOMPOSITION && decompositionMode != FULL_DECOMPOSITION)
                throw new IllegalArgumentException("Wrong decomposition mode.");
            if (decompositionMode == FULL_DECOMPOSITION)
                throw new UnsupportedOperationException(
                        "FULL_DECOMPOSITION is not supported: Flint keeps no compatibility decompositions (D-JDK-15)");
            decmp = decompositionMode;
        }
    }

    /// An independent copy (R23: typed).
    abstract Collator clone();

    /// Equal when `that` is of the same class with the same strength and decomposition.
    bool equals(Object that)
    {
        if (this is that)
            return true;
        if (that is null)
            return false;
        if (typeid(this) != typeid(that))
            return false;
        auto other = cast(Collator) that;
        return strength == other.strength && decmp == other.decmp;
    }

    /// The hash code.
    abstract int hashCode();

    /// `TERTIARY` strength and `CANONICAL_DECOMPOSITION`.
    protected this() pure nothrow @nogc
    {
        strength = TERTIARY;
        decmp = CANONICAL_DECOMPOSITION;
    }
}

/++
A `Collator` built from rules: a list of `<` (primary), `;` (secondary), `,` (tertiary) and `=` (identical)
relations between characters, `&` resets, `/` expansions, `@` (French secondary order) and `!` (Thai and Lao
prevowel reordering). See `java.text.RuleBasedCollator` for the syntax.
+/
class RuleBasedCollator : Collator
{
    private CollationTables tables;
    private CollationElementIterator sourceCursor;
    private CollationElementIterator targetCursor;
    private wchar[] sourceUnits;
    private wchar[] targetUnits;

    private enum int collationKeyOffset = 1;

    /++
    A collator for `rules`, with `TERTIARY` strength and `CANONICAL_DECOMPOSITION`. Throws
    `flint.java.text.ParseException` for malformed rules, as Java does (and `IndexOutOfBoundsException` where Java's
    rule scan overruns its array or a quote ends the rules).
    +/
    this(string rules)
    {
        this(parsed(rules), CANONICAL_DECOMPOSITION);
    }

    private static CollationTables parsed(string rules)
    {
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
        import flint.java.text.internal.collation.builder : FailureKind;
        import flint.java.text.simpledateformat : ParseException;

        BuildFailure failure;
        auto built = buildTables(toUtf16(rules), failure);
        final switch (failure.kind)
        {
        case FailureKind.none:
            return built;
        case FailureKind.parse:
            throw new ParseException(failure.message, failure.offset);
        case FailureKind.arrayIndex:
            throw new ArrayIndexOutOfBoundsException(failure.message);
        case FailureKind.stringIndex:
            throw new IndexOutOfBoundsException(failure.message);
        }
    }

    package this(CollationTables tables, int decomposition)
    {
        setStrength(TERTIARY);
        setDecomposition(decomposition);
        this.tables = tables;
    }

    private this(RuleBasedCollator that)
    {
        setStrength(that.getStrength());
        setDecomposition(that.getDecomposition());
        tables = that.tables;
    }

    /// The rules this collator was built from.
    string getRules() const pure nothrow
    {
        return toUtf8(tables.rules);
    }

    /// A `CollationElementIterator` over `source`.
    CollationElementIterator getCollationElementIterator(string source)
    {
        return new CollationElementIterator(toUtf16(source), this);
    }

    /// A `CollationElementIterator` over the characters of `source`.
    CollationElementIterator getCollationElementIterator(CharacterIterator source)
    {
        return new CollationElementIterator(source, this);
    }

    /// `Collator.compare` under the rules; at `IDENTICAL` strength equal orders fall back to the (normalized)
    /// strings' UTF-16 comparison, as Java's `String.compareTo`.
    override int compare(string source, string target)
    {
        synchronized (this)
            return compareUnits(source, target);
    }

    private int compareUnits(string source, string target)
    {
        if (source == target)
            return EQUAL;
        sourceUnits = toUtf16(source);
        targetUnits = toUtf16(target);
        int result = EQUAL;
        if (sourceCursor is null)
            sourceCursor = new CollationElementIterator(sourceUnits, this);
        else
            sourceCursor.setUnits(sourceUnits);
        if (targetCursor is null)
            targetCursor = new CollationElementIterator(targetUnits, this);
        else
            targetCursor.setUnits(targetUnits);
        int sOrder = 0;
        int tOrder = 0;
        const initialCheckSecTer = getStrength() >= SECONDARY;
        bool checkSecTer = initialCheckSecTer;
        bool checkTertiary = getStrength() >= TERTIARY;
        bool gets = true;
        bool gett = true;
        while (true)
        {
            if (gets)
                sOrder = sourceCursor.next();
            else
                gets = true;
            if (gett)
                tOrder = targetCursor.next();
            else
                gett = true;
            if (sOrder == CollationElementIterator.NULLORDER || tOrder == CollationElementIterator.NULLORDER)
                break;
            const pSOrder = CollationElementIterator.primaryOrder(sOrder);
            const pTOrder = CollationElementIterator.primaryOrder(tOrder);
            if (sOrder == tOrder)
            {
                if (tables.frenchSec && pSOrder != 0 && !checkSecTer)
                {
                    checkSecTer = initialCheckSecTer;
                    checkTertiary = false;
                }
                continue;
            }
            if (pSOrder != pTOrder)
            {
                if (sOrder == 0)
                {
                    gett = false;
                    continue;
                }
                if (tOrder == 0)
                {
                    gets = false;
                    continue;
                }
                if (pSOrder == 0)
                {
                    if (checkSecTer)
                    {
                        result = GREATER;
                        checkSecTer = false;
                    }
                    gett = false;
                }
                else if (pTOrder == 0)
                {
                    if (checkSecTer)
                    {
                        result = LESS;
                        checkSecTer = false;
                    }
                    gets = false;
                }
                else
                    return pSOrder < pTOrder ? LESS : GREATER;
            }
            else if (checkSecTer)
            {
                const secSOrder = CollationElementIterator.secondaryOrder(sOrder);
                const secTOrder = CollationElementIterator.secondaryOrder(tOrder);
                if (secSOrder != secTOrder)
                {
                    result = secSOrder < secTOrder ? LESS : GREATER;
                    checkSecTer = false;
                }
                else if (checkTertiary)
                {
                    const terSOrder = CollationElementIterator.tertiaryOrder(sOrder);
                    const terTOrder = CollationElementIterator.tertiaryOrder(tOrder);
                    if (terSOrder != terTOrder)
                    {
                        result = terSOrder < terTOrder ? LESS : GREATER;
                        checkTertiary = false;
                    }
                }
            }
        }
        if (sOrder != CollationElementIterator.NULLORDER)
        {
            do
            {
                if (CollationElementIterator.primaryOrder(sOrder) != 0)
                    return GREATER;
                if (CollationElementIterator.secondaryOrder(sOrder) != 0 && checkSecTer)
                {
                    result = GREATER;
                    checkSecTer = false;
                }
            }
            while ((sOrder = sourceCursor.next()) != CollationElementIterator.NULLORDER);
        }
        else if (tOrder != CollationElementIterator.NULLORDER)
        {
            do
            {
                if (CollationElementIterator.primaryOrder(tOrder) != 0)
                    return LESS;
                if (CollationElementIterator.secondaryOrder(tOrder) != 0 && checkSecTer)
                {
                    result = LESS;
                    checkSecTer = false;
                }
            }
            while ((tOrder = targetCursor.next()) != CollationElementIterator.NULLORDER);
        }
        if (result == 0 && getStrength() == IDENTICAL)
        {
            if (getDecomposition() == CANONICAL_DECOMPOSITION)
                return javaCompareTo(nfd(sourceUnits), nfd(targetUnits));
            return javaCompareTo(sourceUnits, targetUnits);
        }
        return result;
    }

    /// `Collator.getCollationKey` under the rules.
    override CollationKey getCollationKey(string source)
    {
        synchronized (this)
            return collationKey(source);
    }

    private CollationKey collationKey(string source)
    {
        wchar[] primResult;
        wchar[] secResult;
        wchar[] terResult;
        const compareSec = getStrength() >= SECONDARY;
        const compareTer = getStrength() >= TERTIARY;
        int preSecIgnore = 0;
        sourceUnits = toUtf16(source);
        if (sourceCursor is null)
            sourceCursor = new CollationElementIterator(sourceUnits, this);
        else
            sourceCursor.setUnits(sourceUnits);
        int order;
        while ((order = sourceCursor.next()) != CollationElementIterator.NULLORDER)
        {
            const secOrder = CollationElementIterator.secondaryOrder(order);
            const terOrder = CollationElementIterator.tertiaryOrder(order);
            if (!CollationElementIterator.isIgnorable(order))
            {
                primResult ~= cast(wchar)(CollationElementIterator.primaryOrder(order) + collationKeyOffset);
                if (compareSec)
                {
                    if (tables.frenchSec && preSecIgnore < secResult.length)
                        reverseUnits(secResult, preSecIgnore, secResult.length);
                    secResult ~= cast(wchar)(secOrder + collationKeyOffset);
                    preSecIgnore = cast(int) secResult.length;
                }
                if (compareTer)
                    terResult ~= cast(wchar)(terOrder + collationKeyOffset);
            }
            else
            {
                if (compareSec && secOrder != 0)
                    secResult ~= cast(wchar)(secOrder + tables.maxSecOrder + collationKeyOffset);
                if (compareTer && terOrder != 0)
                    terResult ~= cast(wchar)(terOrder + tables.maxTerOrder + collationKeyOffset);
            }
        }
        if (tables.frenchSec)
        {
            if (preSecIgnore < secResult.length)
                reverseUnits(secResult, preSecIgnore, secResult.length);
            reverseUnits(secResult, 0, secResult.length);
        }
        primResult ~= cast(wchar) 0;
        secResult ~= cast(wchar) 0;
        secResult ~= terResult;
        primResult ~= secResult;
        if (getStrength() == IDENTICAL)
        {
            primResult ~= cast(wchar) 0;
            if (getDecomposition() == CANONICAL_DECOMPOSITION)
                primResult ~= nfd(sourceUnits);
            else
                primResult ~= sourceUnits;
        }
        return new RuleBasedCollationKey(source, primResult.idup);
    }

    /// A copy sharing the tables (R23: typed).
    override RuleBasedCollator clone()
    {
        return new RuleBasedCollator(this);
    }

    /// Equal when `obj` is of the same class, strength and decomposition, with the same rules.
    override bool equals(Object obj)
    {
        if (obj is null || !super.equals(obj))
            return false;
        auto other = cast(RuleBasedCollator) obj;
        return tables.rules == other.tables.rules;
    }

    /// The rules' `String.hashCode`.
    override int hashCode()
    {
        return javaHashCode(tables.rules);
    }

    package inout(CollationTables) getTables() inout pure nothrow @nogc
    {
        return tables;
    }
}

/++
The collation elements of a string under a `RuleBasedCollator`: each `next()` gives the order of the next
character or contraction (an expansion gives several), whose primary, secondary and tertiary parts
`primaryOrder`, `secondaryOrder` and `tertiaryOrder` extract. Offsets count Java's UTF-16 code units.
+/
final class CollationElementIterator
{
    /// The end of the text.
    enum int NULLORDER = 0xffffffff;

    private enum int unmappedCharValue = 0x7FFF0000;

    private NormalizedText text;
    private bool hasText;
    private const(int)[] buffer;
    private int expIndex = 0;
    private int swapOrder = 0;
    private CollationTables ordering;
    private RuleBasedCollator owner;

    package this(const(wchar)[] sourceText, RuleBasedCollator owner)
    {
        this.owner = owner;
        ordering = owner.getTables();
        if (sourceText.length)
        {
            text = NormalizedText(sourceText, mode());
            hasText = true;
        }
    }

    package this(CharacterIterator sourceText, RuleBasedCollator owner)
    {
        this.owner = owner;
        ordering = owner.getTables();
        text = textOf(sourceText);
        hasText = true;
    }

    // Reuses this iterator for `units` (RuleBasedCollator's setText of its cursors).
    package void setUnits(const(wchar)[] units)
    {
        buffer = null;
        swapOrder = 0;
        expIndex = 0;
        text = NormalizedText(units, mode());
        hasText = true;
    }

    /// Back to the start of the text.
    void reset()
    {
        if (hasText)
        {
            if (!text.reset())
                throw new IndexOutOfBoundsException();
            text.mode = mode();
        }
        buffer = null;
        expIndex = 0;
        swapOrder = 0;
    }

    /// The next collation element, or `NULLORDER` at the end of the text.
    int next()
    {
        if (!hasText)
            return NULLORDER;
        text.mode = mode();
        if (buffer !is null)
        {
            if (expIndex < buffer.length)
                return strengthOrder(buffer[expIndex++]);
            buffer = null;
            expIndex = 0;
        }
        else if (swapOrder != 0)
        {
            if (isSupplementary(swapOrder))
            {
                const lead = highSurrogate(swapOrder);
                swapOrder = lowSurrogate(swapOrder);
                return lead << 16;
            }
            const order = swapOrder << 16;
            swapOrder = 0;
            return order;
        }
        const ch = text.next();
        if (ch == NormalizedText.done)
            return NULLORDER;
        int value = ordering.getUnicodeOrder(ch);
        if (value == unmapped)
        {
            swapOrder = ch;
            return unmappedCharValue;
        }
        else if (value >= contractCharIndex)
            value = nextContractChar(ch);
        if (value >= expandCharIndex)
        {
            buffer = ordering.getExpandValueList(value);
            expIndex = 0;
            value = buffer[expIndex++];
        }
        if (ordering.seAsianSwapping)
        {
            if (isThaiPreVowel(ch))
            {
                const consonant = text.next();
                if (isThaiBaseConsonant(consonant))
                {
                    buffer = makeReorderedBuffer(consonant, value, buffer, true);
                    value = buffer[0];
                    expIndex = 1;
                }
                else if (consonant != NormalizedText.done)
                    text.previous();
            }
            if (isLaoPreVowel(ch))
            {
                const consonant = text.next();
                if (isLaoBaseConsonant(consonant))
                {
                    buffer = makeReorderedBuffer(consonant, value, buffer, true);
                    value = buffer[0];
                    expIndex = 1;
                }
                else if (consonant != NormalizedText.done)
                    text.previous();
            }
        }
        return strengthOrder(value);
    }

    /// The previous collation element, or `NULLORDER` at the start of the text.
    int previous()
    {
        if (!hasText)
            return NULLORDER;
        text.mode = mode();
        if (buffer !is null)
        {
            if (expIndex > 0)
                return strengthOrder(buffer[--expIndex]);
            buffer = null;
            expIndex = 0;
        }
        else if (swapOrder != 0)
        {
            if (isSupplementary(swapOrder))
            {
                const lead = highSurrogate(swapOrder);
                swapOrder = lowSurrogate(swapOrder);
                return lead << 16;
            }
            const order = swapOrder << 16;
            swapOrder = 0;
            return order;
        }
        const ch = text.previous();
        if (ch == NormalizedText.done)
            return NULLORDER;
        int value = ordering.getUnicodeOrder(ch);
        if (value == unmapped)
        {
            swapOrder = unmappedCharValue;
            return ch;
        }
        else if (value >= contractCharIndex)
            value = prevContractChar(ch);
        if (value >= expandCharIndex)
        {
            buffer = ordering.getExpandValueList(value);
            expIndex = cast(int) buffer.length;
            value = buffer[--expIndex];
        }
        if (ordering.seAsianSwapping)
        {
            if (isThaiBaseConsonant(ch))
            {
                const vowel = text.previous();
                if (isThaiPreVowel(vowel))
                {
                    buffer = makeReorderedBuffer(vowel, value, buffer, false);
                    expIndex = cast(int) buffer.length - 1;
                    value = buffer[expIndex];
                }
                else
                    text.next();
            }
            if (isLaoBaseConsonant(ch))
            {
                const vowel = text.previous();
                if (isLaoPreVowel(vowel))
                {
                    buffer = makeReorderedBuffer(vowel, value, buffer, false);
                    expIndex = cast(int) buffer.length - 1;
                    value = buffer[expIndex];
                }
                else
                    text.next();
            }
        }
        return strengthOrder(value);
    }

    /// The primary component of a collation element.
    static int primaryOrder(int order) pure nothrow @nogc
    {
        order &= primaryOrderMask;
        return cast(int)(cast(uint) order >>> primaryOrderShift);
    }

    /// The secondary component of a collation element.
    static short secondaryOrder(int order) pure nothrow @nogc
    {
        order = order & secondaryOrderMask;
        return cast(short)(order >> secondaryOrderShift);
    }

    /// The tertiary component of a collation element.
    static short tertiaryOrder(int order) pure nothrow @nogc
    {
        return cast(short)(order & tertiaryOrderMask);
    }

    /++
    Moves to `newOffset` (a UTF-16 index); inside a contracting sequence, to the sequence's start. Throws
    `IndexOutOfBoundsException` for an offset outside the text.
    +/
    void setOffset(int newOffset)
    {
        if (hasText)
        {
            if (newOffset < text.getBeginIndex() || newOffset >= text.getEndIndex())
            {
                if (!text.setIndexOnly(newOffset))
                    throw new IndexOutOfBoundsException();
            }
            else
            {
                if (!text.setIndexOnly(newOffset))
                    throw new IndexOutOfBoundsException();
                int c = text.current();
                if (ordering.usedInContractSeq(c))
                {
                    while (ordering.usedInContractSeq(c))
                        c = text.previous();
                    int last = text.getIndex();
                    while (text.getIndex() <= newOffset)
                    {
                        last = text.getIndex();
                        next();
                    }
                    text.setIndexOnly(last);
                }
            }
        }
        buffer = null;
        expIndex = 0;
        swapOrder = 0;
    }

    /// The offset of the next character to be read (a UTF-16 index).
    int getOffset() const pure nothrow @nogc
    {
        return hasText ? text.getIndex() : 0;
    }

    /// The length of the longest expansion that ends with `order`, at least 1.
    int getMaxExpansion(int order) const pure nothrow @nogc
    {
        return ordering.getMaxExpansion(order);
    }

    /// Iterates over `source` from its start.
    void setText(string source)
    {
        setUnits(toUtf16(source));
    }

    /// Iterates over the characters of `source` from its begin index.
    void setText(CharacterIterator source)
    {
        buffer = null;
        swapOrder = 0;
        expIndex = 0;
        text = textOf(source);
        hasText = true;
    }

    package static bool isIgnorable(int order) pure nothrow @nogc
    {
        return primaryOrder(order) == 0;
    }

    private NormalizedText textOf(CharacterIterator source)
    {
        auto copy = source.clone();
        const begin = copy.getBeginIndex();
        const end = copy.getEndIndex();
        auto units = new wchar[end - begin];
        foreach (i; begin .. end)
            units[i - begin] = copy.setIndex(i);
        return NormalizedText(units, mode(), begin);
    }

    private NormalizerMode mode() const pure nothrow @nogc
    {
        return owner.getDecomposition() == Collator.CANONICAL_DECOMPOSITION ? NormalizerMode.nfd : NormalizerMode.none;
    }

    private int strengthOrder(int order) const pure nothrow @nogc
    {
        const s = owner.getStrength();
        if (s == Collator.PRIMARY)
            order &= primaryDifferenceOnly;
        else if (s == Collator.SECONDARY)
            order &= secondaryDifferenceOnly;
        return order;
    }

    private const(int)[] makeReorderedBuffer(int colFirst, int lastValue, const(int)[] lastExpansion, bool forward)
    {
        int firstValue = ordering.getUnicodeOrder(colFirst);
        if (firstValue >= contractCharIndex)
            firstValue = forward ? nextContractChar(colFirst) : prevContractChar(colFirst);
        const(int)[] firstExpansion = null;
        if (firstValue >= expandCharIndex)
            firstExpansion = ordering.getExpandValueList(firstValue);
        if (!forward)
        {
            const temp1 = firstValue;
            firstValue = lastValue;
            lastValue = temp1;
            const temp2 = firstExpansion;
            firstExpansion = lastExpansion;
            lastExpansion = temp2;
        }
        if (firstExpansion is null && lastExpansion is null)
            return [firstValue, lastValue];
        const firstLength = firstExpansion is null ? 1 : firstExpansion.length;
        const lastLength = lastExpansion is null ? 1 : lastExpansion.length;
        auto result = new int[firstLength + lastLength];
        if (firstExpansion is null)
            result[0] = firstValue;
        else
            result[0 .. firstLength] = firstExpansion[];
        if (lastExpansion is null)
            result[firstLength] = lastValue;
        else
            result[firstLength .. $] = lastExpansion[];
        return result;
    }

    private int nextContractChar(int ch)
    {
        const list = ordering.getContractValues(ch);
        int order = list[0].value;
        int maxLength = cast(int) list[$ - 1].entryName.length;
        auto tempText = text.copy();
        tempText.previous();
        wchar[] key;
        int c = tempText.next();
        while (maxLength > 0 && c != NormalizedText.done)
        {
            appendUnits(key, c);
            maxLength -= c >= 0x10000 ? 2 : 1;
            c = tempText.next();
        }
        maxLength = 1;
        foreach_reverse (i; 1 .. list.length)
        {
            const pair = list[i];
            if (!pair.fwd)
                continue;
            if (startsWith(key, pair.entryName) && pair.entryName.length > maxLength)
            {
                maxLength = cast(int) pair.entryName.length;
                order = pair.value;
            }
        }
        while (maxLength > 1)
        {
            c = text.next();
            maxLength -= c >= 0x10000 ? 2 : 1;
        }
        return order;
    }

    private int prevContractChar(int ch)
    {
        const list = ordering.getContractValues(ch);
        int order = list[0].value;
        int maxLength = cast(int) list[$ - 1].entryName.length;
        auto tempText = text.copy();
        tempText.next();
        wchar[] key;
        int c = tempText.previous();
        while (maxLength > 0 && c != NormalizedText.done)
        {
            appendUnits(key, c);
            maxLength -= c >= 0x10000 ? 2 : 1;
            c = tempText.previous();
        }
        maxLength = 1;
        foreach_reverse (i; 1 .. list.length)
        {
            const pair = list[i];
            if (pair.fwd)
                continue;
            if (startsWith(key, pair.entryName) && pair.entryName.length > maxLength)
            {
                maxLength = cast(int) pair.entryName.length;
                order = pair.value;
            }
        }
        while (maxLength > 1)
        {
            c = text.previous();
            maxLength -= c >= 0x10000 ? 2 : 1;
        }
        return order;
    }
}

/// `RuleBasedCollationKey`: the key's UTF-16 units, compared as Java's `String.compareTo` (clamped to -1, 0, 1).
private final class RuleBasedCollationKey : CollationKey
{
    private immutable(wchar)[] key;

    this(string source, immutable(wchar)[] key) pure nothrow @nogc
    {
        super(source);
        this.key = key;
    }

    override int compareTo(CollationKey target)
    {
        const result = javaCompareTo(key, (cast(RuleBasedCollationKey) target).key);
        if (result <= Collator.LESS)
            return Collator.LESS;
        if (result >= Collator.GREATER)
            return Collator.GREATER;
        return Collator.EQUAL;
    }

    override bool equals(Object target)
    {
        if (this is target)
            return true;
        if (target is null || typeid(this) != typeid(target))
            return false;
        return key == (cast(RuleBasedCollationKey) target).key;
    }

    override int hashCode()
    {
        return javaHashCode(key);
    }

    override byte[] toByteArray() const pure nothrow
    {
        auto dest = new byte[2 * key.length];
        foreach (i, c; key)
        {
            dest[2 * i] = cast(byte)(c >>> 8);
            dest[2 * i + 1] = cast(byte)(c & 0xff);
        }
        return dest;
    }
}

private bool isSupplementary(int cp) pure nothrow @nogc
{
    return cp >= 0x10000 && cp < 0x110000;
}

private int highSurrogate(int cp) pure nothrow @nogc
{
    return 0xD800 + ((cp - 0x10000) >> 10);
}

private int lowSurrogate(int cp) pure nothrow @nogc
{
    return 0xDC00 + ((cp - 0x10000) & 0x3FF);
}

private bool isThaiPreVowel(int ch) pure nothrow @nogc
{
    return ch >= 0x0e40 && ch <= 0x0e44;
}

private bool isThaiBaseConsonant(int ch) pure nothrow @nogc
{
    return ch >= 0x0e01 && ch <= 0x0e2e;
}

private bool isLaoPreVowel(int ch) pure nothrow @nogc
{
    return ch >= 0x0ec0 && ch <= 0x0ec4;
}

private bool isLaoBaseConsonant(int ch) pure nothrow @nogc
{
    return ch >= 0x0e81 && ch <= 0x0eae;
}

private void appendUnits(ref wchar[] key, int c) pure nothrow
{
    if (c >= 0x10000)
    {
        key ~= cast(wchar) highSurrogate(c);
        key ~= cast(wchar) lowSurrogate(c);
    }
    else
        key ~= cast(wchar) c;
}

private bool startsWith(scope const(wchar)[] text, scope const(wchar)[] prefix) pure nothrow @nogc
{
    return prefix.length <= text.length && text[0 .. prefix.length] == prefix;
}

private void reverseUnits(wchar[] text, size_t from, size_t to) pure nothrow @nogc
{
    import flint.java.text.internal.collation.tables : reverse;

    reverse(text, from, to);
}

private string lowerAscii(string text) pure nothrow
{
    foreach (c; text)
        if (c >= 'A' && c <= 'Z')
        {
            auto copy = text.dup;
            foreach (ref d; copy)
                if (d >= 'A' && d <= 'Z')
                    d |= 0x20;
            return copy.idup;
        }
    return text;
}
