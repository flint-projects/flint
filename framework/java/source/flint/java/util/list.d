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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/List.java
 * Modified by the Flint authors.
 */
module flint.java.util.list;

import flint.engine.aot.name : CanonicalName;
import flint.java.util.comparator : Comparator;
import flint.java.util.collection : Collection;
import flint.java.util.arraylist : ArrayList, ImmutableList, isListInterface;
import flint.java.util.collections : Collections;

@safe:

@CanonicalName("flint.java.util.List")
interface List(T) : Collection!T
{
    /// The element at `index`. Throws `IndexOutOfBoundsException`.
    T get(int index);
    /// Replace the element at `index`; the previous element.
    T set(int index, T element);
    /// Insert `element` at `index`.
    void add(int index, T element);
    /// Remove the element at `index`; the removed element.
    T removeAt(int index);
    /// The first index of an element equal to `o`, or -1.
    int indexOf(T o);
    /// The last index of an element equal to `o`, or -1.
    int lastIndexOf(T o);
    /// The elements from `fromIndex` (inclusive) to `toIndex` (exclusive), as a new list.
    List!T subList(int fromIndex, int toIndex);
    /// Sort in place with `c` (stable); null sorts by the natural ordering.
    void sort(Comparator!T c);
    /// The first element. Throws `NoSuchElementException` when empty.
    T getFirst();
    /// The last element. Throws `NoSuchElementException` when empty.
    T getLast();

    static if (!is(T : int))
    {
        /// Java's `List.remove(int index)`.
        final T remove(int index)
        {
            return removeAt(index);
        }
    }

    // Bring Collection's remove(T) into the same overload set.
    alias remove = Collection!T.remove;
    alias add = Collection!T.add;

    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the elements.
    static T[] __flintElements()(List!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable list of `items`.
    static List!T __flintFromElements()(T[] items)
    {
        return new ArrayList!T(items);
    }

    // O4 (F1): IFTI applies no literal narrowing to T, so a scalar instance keeps a function.
    static if (__traits(isScalar, T))
    {
        /// An unmodifiable list of `elements`. With none, one shared empty list per element type, as Java's
        /// `List.of()` returns its one `EMPTY_LIST`.
        static List!T of(T[] elements...)
        {
            if (elements.length == 0)
                return Collections.emptyList!T();
            static if (isListInterface!T)
                return new ImmutableList!T(elements);
            else
                return new ImmutableList!T(elements.dup);
        }
    }
    else
    {
        /// Ditto
        static List!T of()(T[] elements...)
        {
            if (elements.length == 0)
                return Collections.emptyList!T();
            static if (isListInterface!T)
                return new ImmutableList!T(elements);
            else
                return new ImmutableList!T(elements.dup);
        }
    }

    /// An unmodifiable copy of `c`.
    static List!T copyOf()(Collection!T c)
    {
        return new ImmutableList!T(c.toArray());
    }
}

/// Java's `Set`: a collection without duplicates.
