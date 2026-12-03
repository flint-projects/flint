/*
 * Copyright (c) 1998, 2023, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/RBCollationTables.java, EntryPair.java,
// sun/text/UCompactIntArray.java
// Modified by the Flint authors: Java's Vector and IntHashtable are arrays, and strings are UTF-16 slices.

/// The tables a `RuleBasedCollator` compares with (`RBCollationTables`), built by `RBTableBuilder`.
module flint.java.text.internal.collation.tables;

@safe:

/// `RBCollationTables.EXPANDCHARINDEX`: expansion table indexes follow.
enum int expandCharIndex = 0x7E000000;
/// `RBCollationTables.CONTRACTCHARINDEX`: contraction table indexes follow.
enum int contractCharIndex = 0x7F000000;
/// `RBCollationTables.UNMAPPED`.
enum int unmapped = 0xFFFFFFFF;
/// `RBCollationTables.PRIMARYORDERMASK`.
enum int primaryOrderMask = 0xffff0000;
/// `RBCollationTables.SECONDARYORDERMASK`.
enum int secondaryOrderMask = 0x0000ff00;
/// `RBCollationTables.TERTIARYORDERMASK`.
enum int tertiaryOrderMask = 0x000000ff;
/// `RBCollationTables.PRIMARYDIFFERENCEONLY`.
enum int primaryDifferenceOnly = 0xffff0000;
/// `RBCollationTables.SECONDARYDIFFERENCEONLY`.
enum int secondaryDifferenceOnly = 0xffffff00;
/// `RBCollationTables.PRIMARYORDERSHIFT`.
enum int primaryOrderShift = 16;
/// `RBCollationTables.SECONDARYORDERSHIFT`.
enum int secondaryOrderShift = 8;

/// `EntryPair`: a contracting string and its order; `fwd` is false for the reversed copy `previous()` reads.
final class EntryPair
{
    wchar[] entryName; ///
    int value; ///
    bool fwd; ///

    ///
    this(wchar[] name, int value, bool fwd = true) pure nothrow @nogc
    {
        this.entryName = name;
        this.value = value;
        this.fwd = fwd;
    }
}

/++
`UCompactIntArray`: an int per code point, in blocks of 128 shared after `compact`. As in Java, the plane is
`(index & 0x30000) >> 16`, so planes 4 to 16 share the tables of planes 0 to 3.
+/
struct UCompactIntArray
{
    private enum planeMask = 0x30000;
    private enum planeShift = 16;
    private enum planeCount = 0x10;
    private enum codePointMask = 0xffff;
    private enum unicodeCount = 0x10000;
    private enum blockShift = 7;
    private enum blockCount = 1 << blockShift;
    private enum indexShift = 16 - blockShift;
    private enum indexCount = 1 << indexShift;
    private enum blockMask = blockCount - 1;

    private int defaultValue;
    private int[][planeCount] values;
    private short[][planeCount] indices;
    private bool isCompact;
    private bool[][planeCount] blockTouched;
    private bool[planeCount] planeTouched;

    /// Every element `defaultValue`.
    this(int defaultValue) pure nothrow @nogc
    {
        this.defaultValue = defaultValue;
    }

    /// The element of code point `index`.
    int elementAt(int index) const pure nothrow @nogc
    {
        const plane = (index & planeMask) >> planeShift;
        if (!planeTouched[plane])
            return defaultValue;
        index &= codePointMask;
        return values[plane][(indices[plane][index >> blockShift] & 0xFFFF) + (index & blockMask)];
    }

    /// Sets the element of code point `index`.
    void setElementAt(int index, int value) pure nothrow
    {
        if (isCompact)
            expand();
        const plane = (index & planeMask) >> planeShift;
        if (!planeTouched[plane])
            initPlane(plane);
        index &= codePointMask;
        values[plane][index] = value;
        blockTouched[plane][index >> blockShift] = true;
    }

    /// Shares equal untouched blocks.
    void compact() pure nothrow
    {
        if (isCompact)
            return;
        foreach (plane; 0 .. planeCount)
        {
            if (!planeTouched[plane])
                continue;
            int limitCompacted = 0;
            int iBlockStart = 0;
            short iUntouched = -1;
            for (int i = 0; i < indices[plane].length; ++i, iBlockStart += blockCount)
            {
                indices[plane][i] = -1;
                if (!blockTouched[plane][i] && iUntouched != -1)
                    indices[plane][i] = iUntouched;
                else
                {
                    const jBlockStart = limitCompacted * blockCount;
                    if (i > limitCompacted)
                        values[plane][jBlockStart .. jBlockStart + blockCount] = values[plane][iBlockStart
                        .. iBlockStart + blockCount];
                    if (!blockTouched[plane][i])
                        iUntouched = cast(short) jBlockStart;
                    indices[plane][i] = cast(short) jBlockStart;
                    limitCompacted++;
                }
            }
            const newSize = limitCompacted * blockCount;
            values[plane] = values[plane][0 .. newSize].dup;
            blockTouched[plane] = null;
        }
        isCompact = true;
    }

    private void expand() pure nothrow
    {
        if (!isCompact)
            return;
        foreach (plane; 0 .. planeCount)
        {
            if (!planeTouched[plane])
                continue;
            blockTouched[plane] = new bool[indexCount];
            auto tempArray = new int[unicodeCount];
            foreach (i; 0 .. unicodeCount)
            {
                // As Java: `indices[...] & 0xffff + (i & BLOCKMASK)` masks with 0xffff + (i & 127).
                tempArray[i] = values[plane][indices[plane][i >> blockShift] & (0xffff + (i & blockMask))];
                blockTouched[plane][i >> blockShift] = true;
            }
            foreach (i; 0 .. indexCount)
                indices[plane][i] = cast(short)(i << blockShift);
            values[plane] = tempArray;
        }
        isCompact = false;
    }

    private void initPlane(int plane) pure nothrow
    {
        values[plane] = new int[unicodeCount];
        indices[plane] = new short[indexCount];
        blockTouched[plane] = new bool[indexCount];
        planeTouched[plane] = true;
        if (planeTouched[0] && plane != 0)
            indices[plane][] = indices[0][];
        else
            foreach (i; 0 .. indexCount)
                indices[plane][i] = cast(short)(i << blockShift);
        values[plane][] = defaultValue;
    }
}

/// `IntHashtable` as the builder uses it for the contraction flags: a set of code points.
struct CodePointSet
{
    private int[] sorted;

    /// `put(c, 1)`.
    void add(int c) pure nothrow
    {
        size_t low;
        size_t high = sorted.length;
        while (low < high)
        {
            const middle = (low + high) / 2;
            if (sorted[middle] < c)
                low = middle + 1;
            else if (sorted[middle] > c)
                high = middle;
            else
                return;
        }
        sorted ~= 0;
        foreach_reverse (i; low + 1 .. sorted.length)
            sorted[i] = sorted[i - 1];
        sorted[low] = c;
    }

    /// `get(c) == 1`.
    bool contains(int c) const pure nothrow @nogc
    {
        size_t low;
        size_t high = sorted.length;
        while (low < high)
        {
            const middle = (low + high) / 2;
            if (sorted[middle] < c)
                low = middle + 1;
            else if (sorted[middle] > c)
                high = middle;
            else
                return true;
        }
        return false;
    }
}

/// `RBCollationTables`: the rules and the tables built from them, immutable once built.
final class CollationTables
{
    /// The rules, as Java's UTF-16 string.
    wstring rules;
    /// French secondary ordering (`@`).
    bool frenchSec;
    /// Thai and Lao prevowel reordering (`!`).
    bool seAsianSwapping;
    /// The order of each code point, or an expansion or contraction index.
    UCompactIntArray mapping;
    /// The contraction lists; the longest entry of each is last.
    EntryPair[][] contractTable;
    /// The expansion lists.
    int[][] expandTable;
    /// The code points used in contracting sequences.
    CodePointSet contractFlags;
    /// The number of ignorable characters with secondary differences.
    short maxSecOrder;
    /// The number of ignorable characters with tertiary differences.
    short maxTerOrder;

    /// `getContractValues`: the contraction list of `ch`, or null.
    inout(EntryPair)[] getContractValues(int ch) inout pure nothrow @nogc
    {
        const index = mapping.elementAt(ch) - contractCharIndex;
        return index >= 0 ? contractTable[index] : null;
    }

    /// `usedInContractSeq`.
    bool usedInContractSeq(int c) const pure nothrow @nogc
    {
        return contractFlags.contains(c);
    }

    /// `getMaxExpansion`: the length of the longest expansion that ends with `order`, at least 1.
    int getMaxExpansion(int order) const pure nothrow @nogc
    {
        int result = 1;
        foreach (valueList; expandTable)
        {
            const length = cast(int) valueList.length;
            if (length > result && valueList[length - 1] == order)
                result = length;
        }
        return result;
    }

    /// `getExpandValueList`.
    inout(int)[] getExpandValueList(int index) inout pure nothrow @nogc
    {
        return expandTable[index - expandCharIndex];
    }

    /// `getUnicodeOrder`.
    int getUnicodeOrder(int ch) const pure nothrow @nogc
    {
        return mapping.elementAt(ch);
    }
}

/// `RBCollationTables.reverse`: reverses `result[from .. to]`.
void reverse(wchar[] result, size_t from, size_t to) pure nothrow @nogc
{
    if (to <= from)
        return;
    size_t i = from;
    size_t j = to - 1;
    while (i < j)
    {
        const swap = result[i];
        result[i] = result[j];
        result[j] = swap;
        i++;
        j--;
    }
}

/// `RBCollationTables.getEntry`: the index of `name` with direction `fwd` in `list`, or `unmapped`.
int getEntry(scope const(EntryPair)[] list, scope const(wchar)[] name, bool fwd) pure nothrow @nogc
{
    foreach (i, pair; list)
        if (pair.fwd == fwd && pair.entryName == name)
            return cast(int) i;
    return unmapped;
}
