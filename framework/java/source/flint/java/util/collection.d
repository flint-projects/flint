/*
 * Copyright (c) 1997, 2023, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Collection.java
 * Modified by the Flint authors.
 */
module flint.java.util.collection;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.iterable : Iterable;
import flint.java.util.stream : Stream;
import flint.java.util.rawcollection : RawCollection;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Collection, List, Set (R10)

/// Java's `Collection`.
@CanonicalName("flint.java.util.Collection")
interface Collection(T) : Iterable!T, RawCollection
{
    /// Descriptor hooks: a collection of `T`.
    alias __flintElementType = T;

    /// Whether there are no elements.
    bool isEmpty();
    /// Whether an element equals `o`.
    bool contains(T o);
    /// Whether every element of `c` is contained.
    bool containsAll(Collection!T c);
    /// Add `e`; whether the collection changed.
    bool add(T e);
    /// Remove one element equal to `o`; whether the collection changed.
    bool remove(T o);
    /// Add every element of `c`; whether the collection changed.
    bool addAll(Collection!T c);
    /// Remove every element contained in `c`; whether the collection changed.
    bool removeAll(Collection!T c);
    /// Keep only elements contained in `c`; whether the collection changed.
    bool retainAll(Collection!T c);
    /// Remove every element matching `filter`; whether the collection changed.
    bool removeIf(bool delegate(T) @safe filter);
    /// The elements, in iteration order, as a new D array.
    T[] toArray();

    /// A sequential stream of the elements. A template (non-virtual, instantiated only where it is called), so a
    /// `Collection!T` does not instantiate `Stream!T` and its operations for every element type (playbook B-1).
    Stream!T stream()()
    {
        return Stream!T.ofArray(toArray());
    }

    /// Java's `equals` (declared so it can be called through the interface).
    bool equals(Object o);
    /// Java's `hashCode`.
    int hashCode();
    /// `[a, b, c]`.
    string toString();
}

/// Java's `List`: an ordered collection with positional access.
