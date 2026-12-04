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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/BreakIterator.java,
// sun/util/locale/provider/BreakIteratorProviderImpl.java (GraphemeBreakIterator), jdk/internal/util/regex/
// Grapheme.java, sun/text/RuleBasedBreakIterator.java
// Modified by the Flint authors: one leaf for the family (the factories create the implementations); the rule data
// is decoded at generation time (tools/GenBreakData.java); Thai's dictionary-based word and line iterators are not
// provided (D-JDK-16).

/++
The Java type `java.text.BreakIterator`, with Java 21's character (extended grapheme cluster), word, line and
sentence instances. Offsets count Java's UTF-16 code units.

Every locale gets java.base's rule-based word, line and sentence iterators, as Java without the jdk.localedata
module does. With the complete locale set registered (`flint.java.locale.all.registerAllLocales()`), Java gives
Thai a dictionary-based word and line iterator; Flint does not keep the Thai dictionary, so those two factories
throw `UnsupportedOperationException` for a Thai locale then (D-JDK-16).
+/
module flint.java.text.breakiterator;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.characteriterator : CharacterIterator;
import flint.java.text.internal.breaks.data.layout : BreakRules;
import flint.java.text.stringcharacteriterator : StringCharacterIterator;
import flint.java.util.locale : Locale;

@safe:

/++
Boundaries in text: characters (user-perceived characters, extended grapheme clusters), words, line-break
opportunities and sentences. `setText` gives the text; `first`, `last`, `next`, `previous`, `following` and
`preceding` move between boundaries and return their offsets, or `DONE`.
+/
abstract class BreakIterator
{
    /// Returned by `next`, `previous`, `following` and `preceding` when there is no such boundary.
    enum int DONE = -1;

    /// Constructor for subclasses.
    protected this() pure nothrow @nogc
    {
    }

    /// An independent copy (R23: typed).
    abstract BreakIterator clone();

    /// Moves to the first boundary and returns it.
    abstract int first();

    /// Moves to the last boundary and returns it.
    abstract int last();

    /// Moves `n` boundaries forward (backward when negative) and returns the boundary reached, or `DONE`.
    abstract int next(int n);

    /// Moves to the next boundary and returns it, or `DONE` at the end.
    abstract int next();

    /// Moves to the previous boundary and returns it, or `DONE` at the start.
    abstract int previous();

    /// Moves to the first boundary after `offset` and returns it, or `DONE`.
    abstract int following(int offset);

    /// Moves to the last boundary before `offset` and returns it, or `DONE`.
    int preceding(int offset)
    {
        int pos = following(offset);
        while (pos >= offset && pos != DONE)
            pos = previous();
        return pos;
    }

    /// Whether `offset` is a boundary (it moves the current position there or after).
    bool isBoundary(int offset)
    {
        if (offset == 0)
            return true;
        const boundary = following(offset - 1);
        if (boundary == DONE)
            throw new IllegalArgumentException();
        return boundary == offset;
    }

    /// The current boundary.
    abstract int current();

    /// The text being scanned.
    abstract CharacterIterator getText();

    /// Scans `newText`, from its start.
    void setText(string newText)
    {
        setText(new StringCharacterIterator(newText));
    }

    /// Scans `newText`, from its begin index.
    abstract void setText(CharacterIterator newText);

    /// Word boundaries of `Locale.getDefault()` (D-JDK-11).
    static BreakIterator getWordInstance()
    {
        return getWordInstance(Locale.getDefault());
    }

    /// Word boundaries of `locale`. Throws `UnsupportedOperationException` for a Thai locale while the complete
    /// locale set is registered (D-JDK-16).
    static BreakIterator getWordInstance(const Locale locale)
    {
        import word = flint.java.text.internal.breaks.data.word;

        refuseDictionary(locale, "word");
        return new RuleBasedBreakIterator(&word.rules);
    }

    /// Line-break opportunities of `Locale.getDefault()` (D-JDK-11).
    static BreakIterator getLineInstance()
    {
        return getLineInstance(Locale.getDefault());
    }

    /// Line-break opportunities of `locale`. Throws `UnsupportedOperationException` for a Thai locale while the
    /// complete locale set is registered (D-JDK-16).
    static BreakIterator getLineInstance(const Locale locale)
    {
        import line = flint.java.text.internal.breaks.data.line;

        refuseDictionary(locale, "line");
        return new RuleBasedBreakIterator(&line.rules);
    }

    /// Character (extended grapheme cluster) boundaries of `Locale.getDefault()` (D-JDK-11).
    static BreakIterator getCharacterInstance()
    {
        return getCharacterInstance(Locale.getDefault());
    }

    /// Character boundaries: Unicode 15.0's extended grapheme clusters, the same for every locale.
    static BreakIterator getCharacterInstance(const Locale locale)
    {
        return new GraphemeBreakIterator();
    }

    /// Sentence boundaries of `Locale.getDefault()` (D-JDK-11).
    static BreakIterator getSentenceInstance()
    {
        return getSentenceInstance(Locale.getDefault());
    }

    /// Sentence boundaries of `locale` (java.base's rules for every locale, as Java's).
    static BreakIterator getSentenceInstance(const Locale locale)
    {
        import sentence = flint.java.text.internal.breaks.data.sentence;

        return new RuleBasedBreakIterator(&sentence.rules);
    }
}

// Java's JRE adapter gives a locale whose BreakIteratorInfo chain reaches the Thai bundle (language th) a
// DictionaryBasedBreakIterator for words and lines; that bundle exists only in jdk.localedata.
private void refuseDictionary(const Locale locale, string kind)
{
    import flint.java.util.internal.locale.provider : activeTables;

    if (locale.getLanguage() == "th" && activeTables() !is null)
        throw new UnsupportedOperationException(
                "The Thai " ~ kind
                ~ " BreakIterator is dictionary-based; Flint does not keep the Thai dictionary (D-JDK-16)");
}

// ---------------------------------------------------------------------------------------------------------------
// GraphemeBreakIterator (BreakIteratorProviderImpl) and Grapheme.nextBoundary

private final class GraphemeBreakIterator : BreakIterator
{
    alias setText = BreakIterator.setText;

    private CharacterIterator ci;
    private int offset;
    private int[] boundaries;
    private int boundaryIndex;

    this()
    {
        setText("");
    }

    private this(GraphemeBreakIterator that) pure nothrow @nogc
    {
        ci = that.ci;
        offset = that.offset;
        boundaries = that.boundaries;
        boundaryIndex = that.boundaryIndex;
    }

    // Object.clone: a shallow copy, sharing the text and the boundary list, as Java's.
    override GraphemeBreakIterator clone()
    {
        return new GraphemeBreakIterator(this);
    }

    override int first()
    {
        boundaryIndex = 0;
        return current();
    }

    override int last()
    {
        boundaryIndex = cast(int) boundaries.length - 1;
        return current();
    }

    override int next(int n)
    {
        if (n == 0)
            return offset;
        boundaryIndex = boundaryIndex + n;
        if (boundaryIndex < 0)
        {
            boundaryIndex = 0;
            current();
            return DONE;
        }
        if (boundaryIndex >= boundaries.length)
        {
            boundaryIndex = cast(int) boundaries.length - 1;
            current();
            return DONE;
        }
        return current();
    }

    override int next()
    {
        return next(1);
    }

    override int previous()
    {
        return next(-1);
    }

    override int following(int offset)
    {
        const lastBoundary = boundaries[$ - 1];
        if (offset < boundaries[0] || offset > lastBoundary)
            throw new IllegalArgumentException("offset is out of bounds: " ~ decimal(offset));
        if (offset == this.offset && this.offset == lastBoundary)
            return DONE;
        const found = binarySearch(boundaries, offset + 1 < lastBoundary ? offset + 1 : lastBoundary);
        boundaryIndex = found < 0 ? -found - 1 : found;
        return current();
    }

    override int current()
    {
        offset = boundaries[boundaryIndex];
        return offset;
    }

    override CharacterIterator getText()
    {
        return ci;
    }

    override void setText(CharacterIterator newText)
    {
        ci = newText;
        const end = ci.getEndIndex();
        int[] found;
        for (int b = ci.getBeginIndex(); b < end;)
        {
            found ~= b;
            b = nextBoundary(ci, b, end);
        }
        found ~= end;
        boundaries = found;
        boundaryIndex = 0;
        offset = ci.getIndex();
    }

    override bool isBoundary(int offset)
    {
        if (offset < boundaries[0] || offset > boundaries[$ - 1])
            throw new IllegalArgumentException("offset is out of bounds: " ~ decimal(offset));
        return binarySearch(boundaries, offset) >= 0;
    }

    // Objects.hash(ci, offset, boundaries, boundaryIndex).
    override size_t toHash() nothrow
    {
        int listHash = 1;
        foreach (b; boundaries)
            listHash = 31 * listHash + b;
        int h = 1;
        h = 31 * h + (ci is null ? 0 : cast(int)(cast(Object) ci).toHash());
        h = 31 * h + offset;
        h = 31 * h + listHash;
        h = 31 * h + boundaryIndex;
        return cast(size_t) cast(uint) h;
    }

    override bool opEquals(Object o)
    {
        auto that = cast(GraphemeBreakIterator) o;
        return that !is null && sameText(ci, that.ci) && offset == that.offset
            && boundaries == that.boundaries && boundaryIndex == that.boundaryIndex;
    }
}

// Grapheme.nextBoundary over the CharacterIterator as BreakIteratorProviderImpl's CharacterIteratorCharSequence
// reads it: length() is the end index, and charAt moves the iterator.
private int nextBoundary(CharacterIterator src, int off, int limit)
{
    import types = flint.java.text.internal.breaks.data.graphemetypes;

    const length = src.getEndIndex();
    int ch0 = codePointAt(src, off, length);
    int ret = off + (ch0 >= 0x10000 ? 2 : 1);
    int t0 = graphemeType(ch0);
    int riCount = t0 == regionalIndicator ? 1 : 0;
    bool gb11 = t0 == extendedPictographic;
    while (ret < limit)
    {
        const ch1 = codePointAt(src, ret, length);
        const t1 = graphemeType(ch1);
        if (gb11 && t0 == zwj && t1 == extendedPictographic)
        {
            // GB11 continues.
        }
        else if (riCount % 2 == 1 && t0 == regionalIndicator && t1 == regionalIndicator)
        {
            // GB12 continues.
        }
        else if (graphemeRules[t0][t1])
        {
            if (ret > off)
                break;
            gb11 = t1 == extendedPictographic;
            riCount = 0;
        }
        riCount += t1 == regionalIndicator ? 1 : 0;
        t0 = t1;
        ret += ch1 >= 0x10000 ? 2 : 1;
    }
    return ret;
}

// Character.codePointAt(CharSequence, index) over CharacterIteratorCharSequence.
private int codePointAt(CharacterIterator src, int index, int length)
{
    src.setIndex(index);
    const c1 = src.current();
    if (c1 >= 0xD800 && c1 <= 0xDBFF && ++index < length)
    {
        src.setIndex(index);
        const c2 = src.current();
        if (c2 >= 0xDC00 && c2 <= 0xDFFF)
            return 0x10000 + ((c1 - 0xD800) << 10) + (c2 - 0xDC00);
    }
    return c1;
}

private enum : int
{
    other = 0,
    cr = 1,
    lf = 2,
    control = 3,
    extend = 4,
    zwj = 5,
    regionalIndicator = 6,
    prepend = 7,
    spacingMark = 8,
    hangulL = 9,
    hangulV = 10,
    hangulT = 11,
    hangulLV = 12,
    hangulLVT = 13,
    extendedPictographic = 14,
}

// Grapheme.getType, from the generated runs.
private int graphemeType(int cp) pure nothrow @nogc
{
    import types = flint.java.text.internal.breaks.data.graphemetypes;

    const runs = types.runs[];
    size_t low;
    size_t high = runs.length;
    while (high - low > 1)
    {
        const middle = (low + high) / 2;
        if ((runs[middle] >> 4) <= cast(uint) cp)
            low = middle;
        else
            high = middle;
    }
    return runs[low] & 0xF;
}

// Grapheme's rules table: whether there is a boundary between types t0 and t1 (GB3 to GB999; nextBoundary handles
// GB11 and GB12), built at compile time as Grapheme's static initializer builds it.
private immutable bool[extendedPictographic + 1][extendedPictographic + 1] graphemeRules = graphemeRuleTable();

private bool[extendedPictographic + 1][extendedPictographic + 1] graphemeRuleTable() pure nothrow @nogc
{
    enum last = extendedPictographic;
    bool[last + 1][last + 1] rules;
    foreach (i; 0 .. last + 1) // GB999 Any + Any
        rules[i][] = true;
    foreach (j; [hangulL, hangulV, hangulLV, hangulLVT]) // GB6 L x (L | V | LV | LVT)
        rules[hangulL][j] = false;
    foreach (i; [hangulLV, hangulV]) // GB7 (LV | V) x (V | T)
    {
        rules[i][hangulV] = false;
        rules[i][hangulT] = false;
    }
    rules[hangulLVT][hangulT] = false; // GB8 (LVT | T) x T
    rules[hangulT][hangulT] = false;
    foreach (i; 0 .. last + 1) // GB9 x (Extend | ZWJ), GB9a x SpacingMark, GB9b Prepend x
    {
        rules[i][extend] = false;
        rules[i][zwj] = false;
        rules[i][spacingMark] = false;
        rules[prepend][i] = false;
    }
    foreach (i; 0 .. last + 1) // GB4 (Control | CR | LF) +, GB5 + (Control | CR | LF)
        foreach (j; cr .. control + 1)
        {
            rules[i][j] = true;
            rules[j][i] = true;
        }
    rules[cr][lf] = false; // GB3 CR x LF
    rules[extendedPictographic][extend] = false; // GB11 Extended_Pictographic x (Extend | ZWJ)
    rules[extendedPictographic][zwj] = false;
    return rules;
}

// ---------------------------------------------------------------------------------------------------------------
// RuleBasedBreakIterator

private final class RuleBasedBreakIterator : BreakIterator
{
    alias setText = BreakIterator.setText;

    private enum byte ignore = -1;
    private enum short startState = 1;
    private enum short stopState = 0;
    private enum int doneChar = 0xFFFF; // CharacterIterator.DONE as an int

    private immutable(BreakRules)* rules;
    private int numCategories;
    private CharacterIterator text;
    private int cachedLastKnownBreak = DONE;

    this(immutable(BreakRules)* rules) pure nothrow @nogc
    {
        this.rules = rules;
        numCategories = cast(int)(rules.stateTable.length / rules.endStates.length);
    }

    override RuleBasedBreakIterator clone()
    {
        auto result = new RuleBasedBreakIterator(rules);
        result.cachedLastKnownBreak = cachedLastKnownBreak;
        if (text !is null)
            result.text = text.clone();
        return result;
    }

    override bool opEquals(Object that)
    {
        auto other = cast(RuleBasedBreakIterator) that;
        if (other is null || rules.checksum != other.rules.checksum)
            return false;
        if (text is null)
            return other.text is null;
        return sameText(text, other.text);
    }

    override size_t toHash() nothrow
    {
        return cast(size_t) cast(uint) cast(int) rules.checksum;
    }

    override string toString() const
    {
        return "[checksum=0x" ~ hexLong(rules.checksum) ~ ']';
    }

    override int first()
    {
        auto t = getText();
        t.first();
        return t.getIndex();
    }

    override int last()
    {
        auto t = getText();
        t.setIndex(t.getEndIndex());
        return t.getIndex();
    }

    override int next(int n)
    {
        int result = current();
        while (n > 0)
        {
            result = handleNext();
            --n;
        }
        while (n < 0)
        {
            result = previous();
            ++n;
        }
        return result;
    }

    override int next()
    {
        return handleNext();
    }

    override int previous()
    {
        auto text = getText();
        if (current() == text.getBeginIndex())
            return DONE;
        const start = current();
        int lastResult = cachedLastKnownBreak;
        if (lastResult >= start || lastResult <= DONE)
        {
            getPrevious();
            lastResult = handlePrevious();
        }
        else
            text.setIndex(lastResult);
        int result = lastResult;
        while (result != DONE && result < start)
        {
            lastResult = result;
            result = handleNext();
        }
        text.setIndex(lastResult);
        cachedLastKnownBreak = lastResult;
        return lastResult;
    }

    private int getPrevious()
    {
        const c2 = text.previous();
        if (isLow(c2) && text.getIndex() > text.getBeginIndex())
        {
            const c1 = text.previous();
            if (isHigh(c1))
                return toCodePoint(c1, c2);
            text.next();
        }
        return c2;
    }

    private int getCurrent()
    {
        const c1 = text.current();
        if (isHigh(c1) && text.getIndex() < text.getEndIndex())
        {
            const c2 = text.next();
            text.previous();
            if (isLow(c2))
                return toCodePoint(c1, c2);
        }
        return c1;
    }

    private int getCurrentCodePointCount()
    {
        const c1 = text.current();
        if (isHigh(c1) && text.getIndex() < text.getEndIndex())
        {
            const c2 = text.next();
            text.previous();
            if (isLow(c2))
                return 2;
        }
        return 1;
    }

    private int getNext()
    {
        int index = text.getIndex();
        const endIndex = text.getEndIndex();
        if (index == endIndex || (index += getCurrentCodePointCount()) >= endIndex)
            return doneChar;
        text.setIndex(index);
        return getCurrent();
    }

    private int getNextIndex()
    {
        const index = text.getIndex() + getCurrentCodePointCount();
        const endIndex = text.getEndIndex();
        return index > endIndex ? endIndex : index;
    }

    private static void checkOffset(int offset, CharacterIterator text)
    {
        if (offset < text.getBeginIndex() || offset > text.getEndIndex())
            throw new IllegalArgumentException("offset out of bounds");
    }

    override int following(int offset)
    {
        auto text = getText();
        checkOffset(offset, text);
        text.setIndex(offset);
        if (offset == text.getBeginIndex())
        {
            cachedLastKnownBreak = handleNext();
            return cachedLastKnownBreak;
        }
        int result = cachedLastKnownBreak;
        if (result >= offset || result <= DONE)
            result = handlePrevious();
        else
            text.setIndex(result);
        while (result != DONE && result <= offset)
            result = handleNext();
        cachedLastKnownBreak = result;
        return result;
    }

    override int preceding(int offset)
    {
        auto text = getText();
        checkOffset(offset, text);
        text.setIndex(offset);
        return previous();
    }

    override bool isBoundary(int offset)
    {
        auto text = getText();
        checkOffset(offset, text);
        if (offset == text.getBeginIndex())
            return true;
        return following(offset - 1) == offset;
    }

    override int current()
    {
        return getText().getIndex();
    }

    override CharacterIterator getText()
    {
        if (text is null)
            text = new StringCharacterIterator("");
        return text;
    }

    override void setText(CharacterIterator newText)
    {
        const end = newText.getEndIndex();
        bool goodIterator;
        try
        {
            newText.setIndex(end);
            goodIterator = newText.getIndex() == end;
        }
        catch (IllegalArgumentException e)
            goodIterator = false;
        text = goodIterator ? newText : new SafeCharIterator(newText);
        text.first();
        cachedLastKnownBreak = DONE;
    }

    private int handleNext()
    {
        auto text = getText();
        if (text.getIndex() == text.getEndIndex())
            return DONE;
        int result = getNextIndex();
        int lookaheadResult = 0;
        int state = startState;
        int c = getCurrent();
        while (c != doneChar && state != stopState)
        {
            const category = lookupCategory(c);
            if (category != ignore)
                state = rules.stateTable[state * numCategories + category];
            if (rules.lookaheadStates[state])
            {
                if (rules.endStates[state])
                    result = lookaheadResult;
                else
                    lookaheadResult = getNextIndex();
            }
            else if (rules.endStates[state])
                result = getNextIndex();
            c = getNext();
        }
        if (c == doneChar && lookaheadResult == text.getEndIndex())
            result = lookaheadResult;
        text.setIndex(result);
        return result;
    }

    private int handlePrevious()
    {
        auto text = getText();
        int state = startState;
        int category = 0;
        int lastCategory = 0;
        int c = getCurrent();
        while (c != doneChar && state != stopState)
        {
            lastCategory = category;
            category = lookupCategory(c);
            if (category != ignore)
                state = rules.backwardsStateTable[state * numCategories + category];
            c = getPrevious();
        }
        if (c != doneChar)
        {
            if (lastCategory != ignore)
            {
                getNext();
                getNext();
            }
            else
                getNext();
        }
        return text.getIndex();
    }

    private int lookupCategory(int c) const pure nothrow @nogc
    {
        if (c < 0x10000)
            return rules.bmpData[(rules.bmpIndices[c >> 7] & 0xFFFF) + (c & 0x7F)];
        // SupplementaryCharacterData.getValue.
        const table = rules.supplementary;
        size_t i = 0;
        size_t j = table.length;
        --j; // the table ends with a sentinel run
        while (true)
        {
            const k = (i + j) / 2;
            const start = table[k] >> 8;
            const end = table[k + 1] >> 8;
            if (c < start)
                j = k;
            else if (c > end - 1)
                i = k;
            else
            {
                const v = table[k] & 0xFF;
                return v == 0xFF ? ignore : v;
            }
        }
    }
}

// RuleBasedBreakIterator.SafeCharIterator: for an iterator whose setIndex(end) fails.
private final class SafeCharIterator : CharacterIterator
{
    private CharacterIterator base;
    private int rangeStart;
    private int rangeLimit;
    private int currentIndex;

    this(CharacterIterator base)
    {
        this.base = base;
        this.rangeStart = base.getBeginIndex();
        this.rangeLimit = base.getEndIndex();
        this.currentIndex = base.getIndex();
    }

    wchar first()
    {
        return setIndex(rangeStart);
    }

    wchar last()
    {
        return setIndex(rangeLimit - 1);
    }

    wchar current()
    {
        if (currentIndex < rangeStart || currentIndex >= rangeLimit)
            return DONE;
        return base.setIndex(currentIndex);
    }

    wchar next()
    {
        currentIndex++;
        if (currentIndex >= rangeLimit)
        {
            currentIndex = rangeLimit;
            return DONE;
        }
        return base.setIndex(currentIndex);
    }

    wchar previous()
    {
        currentIndex--;
        if (currentIndex < rangeStart)
        {
            currentIndex = rangeStart;
            return DONE;
        }
        return base.setIndex(currentIndex);
    }

    wchar setIndex(int i)
    {
        if (i < rangeStart || i > rangeLimit)
            throw new IllegalArgumentException("Invalid position");
        currentIndex = i;
        return current();
    }

    int getBeginIndex()
    {
        return rangeStart;
    }

    int getEndIndex()
    {
        return rangeLimit;
    }

    int getIndex()
    {
        return currentIndex;
    }

    SafeCharIterator clone()
    {
        auto copy = new SafeCharIterator(base.clone());
        copy.currentIndex = currentIndex;
        return copy;
    }
}

// `a.equals(b)` for the iterators Flint provides; another implementation equals only itself.
private bool sameText(CharacterIterator a, CharacterIterator b)
{
    if (a is b)
        return true;
    auto x = cast(StringCharacterIterator) a;
    auto y = cast(StringCharacterIterator) b;
    return x !is null && y !is null && x.equals(y);
}

private bool isHigh(int c) pure nothrow @nogc
{
    return c >= 0xD800 && c <= 0xDBFF;
}

private bool isLow(int c) pure nothrow @nogc
{
    return c >= 0xDC00 && c <= 0xDFFF;
}

private int toCodePoint(int high, int low) pure nothrow @nogc
{
    return 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00);
}

// Collections.binarySearch over sorted ints: the index of `key`, or -(insertion point) - 1.
private int binarySearch(scope const(int)[] list, int key) pure nothrow @nogc
{
    int low = 0;
    int high = cast(int) list.length - 1;
    while (low <= high)
    {
        const mid = (low + high) >>> 1;
        const midVal = list[mid];
        if (midVal < key)
            low = mid + 1;
        else if (midVal > key)
            high = mid - 1;
        else
            return mid;
    }
    return -(low + 1);
}

private string decimal(int value) pure nothrow
{
    char[12] digits = void;
    size_t start = digits.length;
    long magnitude = value < 0 ? -cast(long) value : value;
    do
    {
        digits[--start] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude);
    if (value < 0)
        digits[--start] = '-';
    return digits[start .. $].idup;
}

private string hexLong(long value) pure nothrow
{
    char[16] digits = void;
    size_t start = digits.length;
    ulong bits = value;
    do
    {
        const d = bits & 0xF;
        digits[--start] = cast(char)(d < 10 ? '0' + d : 'a' + d - 10);
        bits >>>= 4;
    }
    while (bits);
    return digits[start .. $].idup;
}
