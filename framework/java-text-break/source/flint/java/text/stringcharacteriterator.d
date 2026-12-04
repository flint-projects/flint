/*
 * Copyright (c) 1996, 2021, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/StringCharacterIterator.java
// Modified by the Flint authors: the text is a D string iterated as Java's UTF-16 code units.

/// The Java type `java.text.StringCharacterIterator`.
module flint.java.text.stringcharacteriterator;

import flint.java.lang.javaobject : JavaObject;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.text.characteriterator : CharacterIterator;
import flint.java.text.internal.utf16units : javaHashCode, toUtf16;

@safe:

/// A `CharacterIterator` over a string. Indexes count Java's UTF-16 code units.
final class StringCharacterIterator : CharacterIterator
{
    mixin JavaObject;

    private const(wchar)[] text;
    private int begin;
    private int end;
    private int pos;

    /// Over all of `text`, at its start.
    this(string text)
    {
        this(text, 0);
    }

    /// Over all of `text`, at `pos`. Throws `IllegalArgumentException` when `pos` is outside the text.
    this(string text, int pos)
    {
        this(text, 0, cast(int) toUtf16(text).length, pos);
    }

    /// Over `text[begin .. end]` (UTF-16 indexes), at `pos`. Throws `IllegalArgumentException` for an invalid
    /// range or position.
    this(string text, int begin, int end, int pos)
    {
        this.text = toUtf16(text);
        if (begin < 0 || begin > end || end > this.text.length)
            throw new IllegalArgumentException("Invalid substring range");
        if (pos < begin || pos > end)
            throw new IllegalArgumentException("Invalid position");
        this.begin = begin;
        this.end = end;
        this.pos = pos;
    }

    /// Resets this iterator to all of `text`, at its start.
    void setText(string text) pure nothrow
    {
        this.text = toUtf16(text);
        this.begin = 0;
        this.end = cast(int) this.text.length;
        this.pos = 0;
    }

    /// `CharacterIterator.first`.
    wchar first() pure nothrow @nogc
    {
        pos = begin;
        return current();
    }

    /// `CharacterIterator.last`.
    wchar last() pure nothrow @nogc
    {
        pos = end != begin ? end - 1 : end;
        return current();
    }

    /// `CharacterIterator.setIndex`.
    wchar setIndex(int p) pure
    {
        if (p < begin || p > end)
            throw new IllegalArgumentException("Invalid index");
        pos = p;
        return current();
    }

    /// `CharacterIterator.current`.
    wchar current() pure nothrow @nogc
    {
        return pos >= begin && pos < end ? text[pos] : DONE;
    }

    /// `CharacterIterator.next`.
    wchar next() pure nothrow @nogc
    {
        if (pos < end - 1)
        {
            pos++;
            return text[pos];
        }
        pos = end;
        return DONE;
    }

    /// `CharacterIterator.previous`.
    wchar previous() pure nothrow @nogc
    {
        if (pos > begin)
        {
            pos--;
            return text[pos];
        }
        return DONE;
    }

    /// `CharacterIterator.getBeginIndex`.
    int getBeginIndex() const pure nothrow @nogc
    {
        return begin;
    }

    /// `CharacterIterator.getEndIndex`.
    int getEndIndex() const pure nothrow @nogc
    {
        return end;
    }

    /// `CharacterIterator.getIndex`.
    int getIndex() const pure nothrow @nogc
    {
        return pos;
    }

    /// Equal when the other object is a `StringCharacterIterator` with the same text, range and position.
    bool equals(Object obj) const
    {
        if (this is obj)
            return true;
        auto that = cast(const StringCharacterIterator) obj;
        if (that is null)
            return false;
        return hashCode() == that.hashCode() && text == that.text && pos == that.pos
            && begin == that.begin && end == that.end;
    }

    /// Java's `text.hashCode() ^ pos ^ begin ^ end`.
    int hashCode() const pure nothrow @nogc
    {
        return javaHashCode(text) ^ pos ^ begin ^ end;
    }

    /// An independent copy (R23: typed).
    StringCharacterIterator clone() const pure nothrow
    {
        auto copy = new StringCharacterIterator(Copy.init);
        copy.text = text;
        copy.begin = begin;
        copy.end = end;
        copy.pos = pos;
        return copy;
    }

    private enum Copy
    {
        init
    }

    private this(Copy) pure nothrow @nogc
    {
    }
}
