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

import flint.java.lang : IndexOutOfBoundsException;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.comparator : Comparator;
import flint.java.util.collection : Collection;
import flint.java.util.arraylist : ArrayList, ImmutableList, isListInterface, checkIndex;
import flint.java.util.collections : Collections;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.sequencedcollection : SequencedCollection;

@safe:

interface List(T) : SequencedCollection!T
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
    /// Add `e` as the first element.
    void addFirst(T e);
    /// Add `e` as the last element.
    void addLast(T e);
    /// Remove and return the first element.
    T removeFirst();
    /// Remove and return the last element.
    T removeLast();
    /// A reverse-ordered live view of this list.
    override List!T reversed();

    /// Java's `List` default methods (rule R3).
    mixin template Defaults()
    {
        /// Java's default: `add(0, e)`.
        void addFirst(T e)
        {
            this.add(0, e);
        }

        /// Java's default: `add(e)`.
        void addLast(T e)
        {
            this.add(e);
        }

        /// Java's default: `get(0)`, or `NoSuchElementException` when empty.
        override T getFirst()
        {
            if (this.isEmpty())
                throw new NoSuchElementException();
            return this.get(0);
        }

        /// Java's default: `get(size() - 1)`, or `NoSuchElementException` when empty.
        override T getLast()
        {
            if (this.isEmpty())
                throw new NoSuchElementException();
            return this.get(this.size() - 1);
        }

        /// Java's default: `remove(0)`, or `NoSuchElementException` when empty.
        T removeFirst()
        {
            if (this.isEmpty())
                throw new NoSuchElementException();
            return this.removeAt(0);
        }

        /// Java's default: `remove(size() - 1)`, or `NoSuchElementException` when empty.
        T removeLast()
        {
            if (this.isEmpty())
                throw new NoSuchElementException();
            return this.removeAt(this.size() - 1);
        }

        /// Java's default: a reverse-ordered live list view.
        List!T reversed()
        {
            return new ReversedList!T(this);
        }
    }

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
    static T[] __flintElements(List!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable list of `items`.
    static List!T __flintFromElements(T[] items)
    {
        return new ArrayList!T(items);
    }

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

    /// An unmodifiable copy of `c`.
    static List!T copyOf(Collection!T c)
    {
        return new ImmutableList!T(c.toArray());
    }
}

/++
The reverse-ordered live view `List.reversed` returns (Java's `ReverseOrderListView`, rule R3). Reads and writes go
through the base list with the index inverted, so mutating the view writes through to the base; `reversed()` of the
view is the base list itself.
+/
package(flint.java.util) final class ReversedList(T) : AbstractList!T
{
    private List!T base;

    this(List!T base) pure nothrow @nogc
    {
        this.base = base;
    }

    override T get(int index)
    {
        checkIndex(index, base.size());
        return base.get(base.size() - 1 - index);
    }

    override T set(int index, T element)
    {
        checkIndex(index, base.size());
        return base.set(base.size() - 1 - index, element);
    }

    override void add(int index, T element)
    {
        if (index < 0 || index > base.size())
            throw new IndexOutOfBoundsException();
        base.add(base.size() - index, element);
    }

    override T removeAt(int index)
    {
        checkIndex(index, base.size());
        return base.removeAt(base.size() - 1 - index);
    }

    override int size()
    {
        return base.size();
    }

    override List!T reversed()
    {
        return base;
    }
}

/// Java's `Set`: a collection without duplicates.
