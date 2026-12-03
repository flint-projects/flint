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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/CharacterIterator.java
// Modified by the Flint authors: Java's char is wchar, and clone is typed (R23).

/// The Java type `java.text.CharacterIterator`.
module flint.java.text.characteriterator;

@safe:

/++
Bidirectional iteration over text: the UTF-16 code units of a range `[getBeginIndex(), getEndIndex())`, with a
current index that may also equal the end index, where `current()` answers `DONE`.
+/
interface CharacterIterator
{
    /// The value returned when the index is outside the text: U+FFFF, which is not a valid Unicode character.
    enum wchar DONE = '\uFFFF';

    /// Moves to the begin index and returns its character, or `DONE` when the text is empty.
    wchar first();

    /// Moves to the last character (end index - 1, or the end index when empty) and returns it, or `DONE`.
    wchar last();

    /// The character at the current index, or `DONE` when the index is the end index.
    wchar current();

    /// Moves one forward and returns that character; at or past the last character, moves to the end and returns
    /// `DONE`.
    wchar next();

    /// Moves one back and returns that character; at the begin index, stays and returns `DONE`.
    wchar previous();

    /// Moves to `position`, within the begin and end indexes (inclusive), and returns its character or `DONE`.
    /// Throws `IllegalArgumentException` for any other position.
    wchar setIndex(int position);

    /// The begin index.
    int getBeginIndex();

    /// The end index: the index just past the text.
    int getEndIndex();

    /// The current index.
    int getIndex();

    /// An independent copy of this iterator.
    CharacterIterator clone();
}
