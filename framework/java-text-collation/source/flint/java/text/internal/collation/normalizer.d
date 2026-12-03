/*
 * Copyright (c) 2005, 2023, Oracle and/or its affiliates. All rights reserved.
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
 *******************************************************************************
 * Copyright (C) 2009-2014, International Business Machines
 * Corporation and others.  All Rights Reserved.
 *******************************************************************************
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/jdk/internal/icu/impl/NormalizerImpl.java
// (canonicalDecomposeWithSingleQuotation, getDecompose), jdk/internal/icu/text/NormalizerBase.java (the
// iteration), sun/text/ComposedCharIter.java.
// Modified by the Flint authors: the canonical decompositions and combining classes are generated tables
// (tools/GenCollationData.java checks them against Temurin's ICU data), and NFD is the decomposition followed by
// the canonical reordering.

/++
Canonical decomposition (NFD) for the collation engine: what `RBTableBuilder` needs from ICU's normalizer (the rule
normalization and the precomposed characters), and the normalizing text iterator `CollationElementIterator` reads
through (`NormalizerBase`, in its NONE and NFD modes). Text is Java's UTF-16.
+/
module flint.java.text.internal.collation.normalizer;

import classes = flint.java.text.internal.collation.data.combiningclasses;
import decompositions = flint.java.text.internal.collation.data.decompositions;

@safe:

/// `UCharacter.getCombiningClass`: the canonical combining class of `c`.
ubyte combiningClass(dchar c) pure nothrow @nogc
{
    if (c < 0x300)
        return 0;
    const table = classes.classes[];
    size_t low;
    size_t high = table.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        const cp = table[middle] >> 8;
        if (cp < c)
            low = middle + 1;
        else if (cp > c)
            high = middle;
        else
            return cast(ubyte) table[middle];
    }
    return 0;
}

/// The full canonical decomposition of `c` from the table, or null; Hangul syllables are algorithmic and absent.
const(wchar)[] tableDecomposition(dchar c) pure nothrow @nogc
{
    if (c < 0xC0)
        return null;
    const keys = decompositions.keys[];
    size_t low;
    size_t high = keys.length;
    while (low < high)
    {
        const middle = (low + high) / 2;
        if (keys[middle] < c)
            low = middle + 1;
        else if (keys[middle] > c)
            high = middle;
        else
            return decompositions.pool[decompositions.starts[middle] .. decompositions.starts[middle + 1]];
    }
    return null;
}

/// Whether `c` is a precomposed Hangul syllable.
bool isHangulSyllable(dchar c) pure nothrow @nogc
{
    return c >= 0xAC00 && c <= 0xD7A3;
}

/// `Normalizer2.getNFDInstance().getDecomposition(c)` into `buffer`: the full decomposition, or null.
const(wchar)[] decomposition(dchar c, return ref wchar[3] buffer) pure nothrow @nogc
{
    if (!isHangulSyllable(c))
        return tableDecomposition(c);
    const index = c - 0xAC00;
    buffer[0] = cast(wchar)(0x1100 + index / 588);
    buffer[1] = cast(wchar)(0x1161 + (index % 588) / 28);
    if (index % 28 == 0)
        return buffer[0 .. 2];
    buffer[2] = cast(wchar)(0x11A7 + index % 28);
    return buffer[0 .. 3];
}

/// `Normalizer2.getNFDInstance().hasBoundaryBefore(c)`: `c` and the start of its decomposition are starters.
bool nfdBoundaryBefore(dchar c) pure nothrow @nogc
{
    if (c < 0x300)
        return true;
    const d = tableDecomposition(c);
    if (!d.length)
        return combiningClass(c) == 0;
    return combiningClass(codePointAt(d, 0)) == 0;
}

/// Appends the NFD of `text` (Java's `Normalizer.normalize(text, NFD)`; lone surrogates stay) to `output`.
void appendNfd(ref wchar[] output, scope const(wchar)[] text) pure nothrow
{
    const start = output.length;
    size_t i;
    while (i < text.length)
    {
        const c = codePointAt(text, i);
        const width = c >= 0x10000 ? 2 : 1;
        wchar[3] buffer = void;
        const d = decomposition(c, buffer);
        if (d.length)
            output ~= d;
        else
            output ~= text[i .. i + width];
        i += width;
    }
    reorder(output[start .. $]);
}

/// The NFD of `text`.
wchar[] nfd(scope const(wchar)[] text) pure nothrow
{
    wchar[] result;
    appendNfd(result, text);
    return result;
}

/// The canonical ordering: each run of non-starters sorted stably by combining class, in place.
private void reorder(wchar[] text) pure nothrow
{
    size_t i;
    while (i < text.length)
    {
        const c = codePointAt(text, i);
        const width = c >= 0x10000 ? 2 : 1;
        const cc = combiningClass(c);
        if (cc == 0 || i == 0)
        {
            i += width;
            continue;
        }
        // Bubble c back over the preceding code points of a higher class.
        size_t at = i;
        while (at > 0)
        {
            const before = codePointBefore(text, at);
            const beforeWidth = before >= 0x10000 ? 2 : 1;
            if (combiningClass(before) <= cc)
                break;
            at -= beforeWidth;
        }
        if (at != i)
        {
            wchar[2] unit = void;
            unit[0 .. width] = text[i .. i + width];
            foreach_reverse (j; at .. i)
                text[j + width] = text[j];
            text[at .. at + width] = unit[0 .. width];
        }
        i += width;
    }
}

/// The code point at `i` (a lone surrogate is itself).
dchar codePointAt(scope const(wchar)[] text, size_t i) pure nothrow @nogc
{
    const c = text[i];
    if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length && text[i + 1] >= 0xDC00 && text[i + 1] <= 0xDFFF)
        return 0x10000 + ((c - 0xD800) << 10) + (text[i + 1] - 0xDC00);
    return c;
}

/// The code point before `i` (a lone surrogate is itself).
dchar codePointBefore(scope const(wchar)[] text, size_t i) pure nothrow @nogc
{
    const c = text[i - 1];
    if (c >= 0xDC00 && c <= 0xDFFF && i >= 2 && text[i - 2] >= 0xD800 && text[i - 2] <= 0xDBFF)
        return 0x10000 + ((text[i - 2] - 0xD800) << 10) + (c - 0xDC00);
    return c;
}

/// Appends `c` as UTF-16.
void appendCodePoint(ref wchar[] output, dchar c) pure nothrow
{
    if (c < 0x10000)
    {
        output ~= cast(wchar) c;
        return;
    }
    output ~= cast(wchar)(0xD800 + ((c - 0x10000) >> 10));
    output ~= cast(wchar)(0xDC00 + ((c - 0x10000) & 0x3FF));
}

/++
`ComposedCharIter`: every Unicode character with a canonical decomposition, other than the Hangul syllables, in
`NormalizerImpl.getDecompose`'s scan order (which skips U+30FF to U+F8FF, U+115BC to U+1D15D and U+1D1C1 to
U+2F7FF, and keeps at most 2,100 characters).
+/
struct ComposedChars
{
    private size_t index;
    private size_t count;

    /// The next precomposed character, or `done`.
    int next() pure nothrow @nogc
    {
        const keys = decompositions.keys[];
        while (index < keys.length && count < 2100)
        {
            const ch = keys[index++];
            if (ch >= 0x2fa1e)
                break;
            if ((ch >= 0x30ff && ch < 0xf900) || (ch >= 0x115bc && ch < 0x1d15e) || (ch >= 0x1d1c1 && ch < 0x2f800))
                continue;
            ++count;
            current = ch;
            return ch;
        }
        index = keys.length;
        return done;
    }

    /// The decomposition of the character `next` returned last.
    const(wchar)[] decomposition() const pure nothrow @nogc
    {
        return tableDecomposition(current);
    }

    private dchar current;

    /// `ComposedCharIter.DONE`.
    enum int done = -1;
}

// ---------------------------------------------------------------------------------------------------------------
// NormalizerImpl.canonicalDecomposeWithSingleQuotation

/// Why `canonicalDecomposeWithSingleQuotation` stopped: Java's scan can step past the end after a supplementary
/// character (it keeps that character's width for the ASCII that follows) and then reads beyond the array.
struct QuotedResult
{
    wchar[] text; ///
    bool overrun; /// Java throws `ArrayIndexOutOfBoundsException` (`index`, `length`).
    int index; ///
    int length; ///
}

/++
`NormalizerImpl.canonicalDecomposeWithSingleQuotation`, which `RBTableBuilder.build` applies to the rules: the
canonical decomposition of every character outside the quick-check range and the Hangul syllables, a decomposition
that starts with rule syntax put in single quotes, and canonical reordering. Ported as Java has it, including the
scan's stale code point width.
+/
QuotedResult canonicalDecomposeWithSingleQuotation(scope const(wchar)[] src) pure nothrow
{
    QuotedResult result;
    wchar[3] hangul = void;
    int srcIndex = 0;
    const srcLimit = cast(int) src.length;
    wchar[] dest = new wchar[src.length * 3];
    int destIndex = 0;
    int destLimit = cast(int) dest.length;
    int prevSrc;
    const(wchar)[] norm;
    int reorderStartIndex = 0;
    int length;
    wchar c1 = 0;
    wchar c2;
    dchar cp = 0;
    enum minNoMaybe = 0x00c0;
    int cc = -1;
    int prevCC = 0;
    int trailCC = -1;
    wchar[] p;
    int pStart = 0;
    for (;;)
    {
        prevSrc = srcIndex;
        while (srcIndex != srcLimit)
        {
            if (srcIndex > srcLimit)
            {
                result.overrun = true;
                result.index = srcIndex;
                result.length = srcLimit;
                return result;
            }
            c1 = src[srcIndex];
            bool quick = c1 < minNoMaybe;
            if (!quick)
            {
                cp = codePointAt(src, srcIndex);
                norm = decomposition(cp, hangul);
                quick = norm is null || (c1 >= 0xac00 && c1 <= 0xd7a3);
            }
            if (!quick)
                break;
            prevCC = 0;
            srcIndex += cp < 0x10000 ? 1 : 2;
        }
        if (srcIndex != prevSrc)
        {
            length = srcIndex - prevSrc;
            if (destIndex + length <= destLimit)
                dest[destIndex .. destIndex + length] = src[prevSrc .. srcIndex];
            destIndex += length;
            reorderStartIndex = destIndex;
        }
        if (srcIndex == srcLimit)
            break;
        srcIndex += cp < 0x10000 ? 1 : 2;
        if (cp < 0x10000)
        {
            c2 = 0;
            length = 1;
            if (c1 >= 0xD800 && c1 <= 0xDFFF)
                norm = null;
        }
        else
        {
            length = 2;
            c2 = src[srcIndex - 1];
        }
        if (norm is null)
        {
            cc = trailCC = combiningClass(cp);
            p = null;
            pStart = -1;
        }
        else
        {
            pStart = 0;
            p = norm.dup;
            length = cast(int) p.length;
            cc = combiningClass(codePointAt(norm, 0));
            trailCC = combiningClass(codePointBefore(norm, norm.length));
            if (length == 1)
            {
                c1 = p[pStart];
                c2 = 0;
                p = null;
                pStart = -1;
            }
        }
        if (destIndex + length * 3 >= destLimit)
        {
            auto grown = new wchar[destLimit * 2];
            grown[0 .. destIndex] = dest[0 .. destIndex];
            dest = grown;
            destLimit = cast(int) dest.length;
        }
        const reorderSplit = destIndex;
        if (p is null)
        {
            if (needSingleQuotation(c1))
            {
                dest[destIndex++] = '\'';
                dest[destIndex++] = c1;
                dest[destIndex++] = '\'';
                trailCC = 0;
            }
            else if (cc != 0 && cc < prevCC)
            {
                destIndex += length;
                trailCC = insertOrdered(dest, reorderStartIndex, reorderSplit, destIndex, c1, c2, cc);
            }
            else
            {
                dest[destIndex++] = c1;
                if (c2 != 0)
                    dest[destIndex++] = c2;
            }
        }
        else
        {
            if (needSingleQuotation(p[pStart]))
            {
                dest[destIndex++] = '\'';
                dest[destIndex++] = p[pStart++];
                dest[destIndex++] = '\'';
                length--;
                do
                    dest[destIndex++] = p[pStart++];
                while (--length > 0);
            }
            else if (cc != 0 && cc < prevCC)
            {
                destIndex += length;
                trailCC = mergeOrdered(dest, reorderStartIndex, reorderSplit, p, pStart, pStart + length);
            }
            else
            {
                do
                    dest[destIndex++] = p[pStart++];
                while (--length > 0);
            }
        }
        prevCC = trailCC;
        if (prevCC == 0)
            reorderStartIndex = destIndex;
    }
    result.text = dest[0 .. destIndex];
    return result;
}

private bool needSingleQuotation(wchar c) pure nothrow @nogc
{
    return (c >= 0x0009 && c <= 0x000D) || (c >= 0x0020 && c <= 0x002F) || (c >= 0x003A && c <= 0x0040)
        || (c >= 0x005B && c <= 0x0060) || (c >= 0x007B && c <= 0x007E);
}

private struct PrevArgs
{
    wchar[] src;
    int start;
    int current;
    wchar c1;
    wchar c2;
}

private struct NextCCArgs
{
    wchar[] source;
    int next;
    int limit;
    wchar c1;
    wchar c2;
}

private bool isLead(wchar c) pure nothrow @nogc
{
    return c >= 0xD800 && c <= 0xDBFF;
}

private bool isTrail(wchar c) pure nothrow @nogc
{
    return c >= 0xDC00 && c <= 0xDFFF;
}

private dchar pair(wchar lead, wchar trail) pure nothrow @nogc
{
    return 0x10000 + ((lead - 0xD800) << 10) + (trail - 0xDC00);
}

private int insertOrdered(wchar[] source, int start, int current, int p, wchar c1, wchar c2, int cc) pure nothrow
{
    int back;
    int preBack;
    int r;
    int prevCC;
    int trailCC = cc;
    if (start < current && cc != 0)
    {
        preBack = back = current;
        PrevArgs prevArgs = PrevArgs(source, start, current, c1, c2);
        prevCC = getPrevCC(prevArgs);
        preBack = prevArgs.current;
        if (cc < prevCC)
        {
            trailCC = prevCC;
            back = preBack;
            while (start < preBack)
            {
                prevCC = getPrevCC(prevArgs);
                preBack = prevArgs.current;
                if (cc >= prevCC)
                    break;
                back = preBack;
            }
            r = p;
            do
                source[--r] = source[--current];
            while (back != current);
        }
    }
    source[current] = c1;
    if (c2 != 0)
        source[current + 1] = c2;
    return trailCC;
}

private int mergeOrdered(wchar[] source, int start, int current, wchar[] data, int next, int limit) pure nothrow
{
    int r;
    int cc;
    int trailCC = 0;
    // As Java: the indexes are compared even though they index two arrays (the caller's parts never coincide).
    const adjacent = current == next;
    NextCCArgs ncArgs = NextCCArgs(data, next, limit);
    if (start != current)
    {
        while (ncArgs.next < ncArgs.limit)
        {
            cc = getNextCC(ncArgs);
            if (cc == 0)
            {
                trailCC = 0;
                if (adjacent)
                    current = ncArgs.next;
                else
                {
                    data[current++] = ncArgs.c1;
                    if (ncArgs.c2 != 0)
                        data[current++] = ncArgs.c2;
                }
                break;
            }
            else
            {
                r = current + (ncArgs.c2 == 0 ? 1 : 2);
                trailCC = insertOrdered(source, start, current, r, ncArgs.c1, ncArgs.c2, cc);
                current = r;
            }
        }
    }
    if (ncArgs.next == ncArgs.limit)
        return trailCC;
    if (!adjacent)
    {
        do
            source[current++] = data[ncArgs.next++];
        while (ncArgs.next != ncArgs.limit);
        ncArgs.limit = current;
    }
    PrevArgs prevArgs;
    prevArgs.src = data;
    prevArgs.start = start;
    prevArgs.current = ncArgs.limit;
    return getPrevCC(prevArgs);
}

private int getNextCC(ref NextCCArgs args) pure nothrow @nogc
{
    args.c1 = args.source[args.next++];
    args.c2 = 0;
    if (isTrail(args.c1))
        return 0;
    if (!isLead(args.c1))
        return combiningClass(args.c1);
    if (args.next != args.limit && isTrail(args.c2 = args.source[args.next]))
    {
        ++args.next;
        return combiningClass(pair(args.c1, args.c2));
    }
    args.c2 = 0;
    return 0;
}

private int getPrevCC(ref PrevArgs args) pure nothrow @nogc
{
    args.c1 = args.src[--args.current];
    args.c2 = 0;
    if (args.c1 < 0x300)
        return 0;
    if (isLead(args.c1))
        return 0;
    if (!isTrail(args.c1))
        return combiningClass(args.c1);
    if (args.current != args.start && isLead(args.c2 = args.src[args.current - 1]))
    {
        --args.current;
        return combiningClass(pair(args.c2, args.c1));
    }
    args.c2 = 0;
    return 0;
}

// ---------------------------------------------------------------------------------------------------------------
// NormalizerBase's iteration

/// The `NormalizerBase` modes the collator uses: `NONE` (`NO_DECOMPOSITION`) and `NFD` (`CANONICAL_DECOMPOSITION`).
enum NormalizerMode : ubyte
{
    none, ///
    nfd, ///
}

/++
`NormalizerBase` over a UTF-16 text: code points of the text normalized one segment (a code point with a boundary
before it and the code points up to the next boundary) at a time; `getIndex` is the segment start while the segment
has code points left, else its end. `base` is the text's first index (a `CharacterIterator`'s begin index).
+/
struct NormalizedText
{
    private const(wchar)[] text;
    private int base;
    private int index;
    /// The mode.
    NormalizerMode mode;
    private int currentIndex;
    private int nextIndex;
    private wchar[] storage;
    private int bufferLength;
    private int bufferPos;

    /// Over `text`, whose first unit has index `base`.
    this(const(wchar)[] text, NormalizerMode mode, int base = 0) pure nothrow
    {
        this.text = text;
        this.mode = mode;
        this.base = base;
        currentIndex = nextIndex = index = 0;
    }

    /// An independent copy (`clone`).
    NormalizedText copy() const pure nothrow
    {
        NormalizedText result;
        result.text = text;
        result.base = base;
        result.index = index;
        result.mode = mode;
        result.currentIndex = currentIndex;
        result.nextIndex = nextIndex;
        result.storage = storage[0 .. bufferLength].dup;
        result.bufferLength = bufferLength;
        result.bufferPos = bufferPos;
        return result;
    }

    /// `next()`: the next code point, or `done`.
    int next() pure nothrow
    {
        if (bufferPos < bufferLength || nextNormalize())
        {
            const c = codePointAt(buffer, bufferPos);
            bufferPos += c >= 0x10000 ? 2 : 1;
            return c;
        }
        return done;
    }

    /// `previous()`: the previous code point, or `done`.
    int previous() pure nothrow
    {
        if (bufferPos > 0 || previousNormalize())
        {
            const c = codePointBefore(buffer, bufferPos);
            bufferPos -= c >= 0x10000 ? 2 : 1;
            return c;
        }
        return done;
    }

    /// `current()`.
    int current() pure nothrow
    {
        if (bufferPos < bufferLength || nextNormalize())
            return codePointAt(buffer, bufferPos);
        return done;
    }

    /// `reset()`: back to index 0. False when 0 is outside the text (Java throws).
    bool reset() pure nothrow @nogc
    {
        if (!setTextIndex(0))
            return false;
        currentIndex = nextIndex = 0;
        clearBuffer();
        return true;
    }

    /// `setIndexOnly(index)`. False when `index` is outside the text (Java throws).
    bool setIndexOnly(int position) pure nothrow @nogc
    {
        if (!setTextIndex(position))
            return false;
        currentIndex = nextIndex = position;
        clearBuffer();
        return true;
    }

    /// `getIndex()`.
    int getIndex() const pure nothrow @nogc
    {
        return bufferPos < bufferLength ? currentIndex : nextIndex;
    }

    /// `getBeginIndex()`.
    int getBeginIndex() const pure nothrow @nogc
    {
        return 0;
    }

    /// `getEndIndex()`: the text's length.
    int getEndIndex() const pure nothrow @nogc
    {
        return cast(int) text.length;
    }

    /// `NormalizerBase.DONE`.
    enum int done = -1;

    private inout(wchar)[] buffer() inout pure nothrow @nogc
    {
        return storage[0 .. bufferLength];
    }

    private void clearBuffer() pure nothrow @nogc
    {
        bufferLength = 0;
        bufferPos = 0;
    }

    private bool setTextIndex(int position) pure nothrow @nogc
    {
        if (position < base || position > base + cast(int) text.length)
            return false;
        index = position - base;
        return true;
    }

    private int nextCodePoint() pure nothrow @nogc
    {
        if (index >= text.length)
            return done;
        const c = codePointAt(text, index);
        index += c >= 0x10000 ? 2 : 1;
        return c;
    }

    private int previousCodePoint() pure nothrow @nogc
    {
        if (index <= 0)
            return done;
        const c = codePointBefore(text, index);
        index -= c >= 0x10000 ? 2 : 1;
        return c;
    }

    private bool hasBoundaryBefore(dchar c) const pure nothrow @nogc
    {
        return mode == NormalizerMode.none || nfdBoundaryBefore(c);
    }

    private void normalize(scope const(wchar)[] segment) pure nothrow
    {
        if (mode == NormalizerMode.none)
        {
            store(segment);
            return;
        }
        wchar[] normalized;
        appendNfd(normalized, segment);
        store(normalized);
    }

    private void store(scope const(wchar)[] units) pure nothrow
    {
        if (storage.length < units.length)
            storage = new wchar[units.length < 16 ? 16 : units.length * 2];
        storage[0 .. units.length] = units[];
        bufferLength = cast(int) units.length;
    }

    private bool nextNormalize() pure nothrow
    {
        clearBuffer();
        currentIndex = nextIndex;
        setTextIndex(nextIndex);
        const from = index;
        int c = nextCodePoint();
        if (c < 0)
            return false;
        while ((c = nextCodePoint()) >= 0)
        {
            if (hasBoundaryBefore(c))
            {
                index -= c >= 0x10000 ? 2 : 1;
                break;
            }
        }
        nextIndex = index + base;
        normalize(text[from .. index]);
        return bufferLength != 0;
    }

    private bool previousNormalize() pure nothrow
    {
        clearBuffer();
        nextIndex = currentIndex;
        setTextIndex(currentIndex);
        const to = index;
        int c;
        while ((c = previousCodePoint()) >= 0)
            if (hasBoundaryBefore(c))
                break;
        currentIndex = index + base;
        normalize(text[index .. to]);
        bufferPos = bufferLength;
        return bufferLength != 0;
    }
}
