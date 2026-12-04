/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/AbstractList.java
 * Modified by the Flint authors.
 */
module flint.java.util.abstractlist;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.objectmethods : javaEquals, javaHashCode;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.string : valueOf;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.list : List;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.arraylist : ArrayList;

@safe:

@CanonicalName("flint.java.util.AbstractList")
abstract class AbstractList(T) : AbstractCollection!T, List!T
{
    /// Java's `get`.
    abstract T get(int index);

    /// Java's `set`.
    T set(int, T)
    {
        throw new UnsupportedOperationException();
    }

    /// Java's `add`.
    void add(int, T)
    {
        throw new UnsupportedOperationException();
    }

    override bool add(T e)
    {
        add(size(), e);
        return true;
    }

    /// Java's `removeAt`.
    T removeAt(int)
    {
        throw new UnsupportedOperationException();
    }

    alias remove = AbstractCollection!T.remove;
    static if (!is(T : int))
        alias remove = List!T.remove;

    /// Java's `indexOf`.
    int indexOf(T o)
    {
        foreach (i; 0 .. size())
            if (javaEquals(get(i), o))
                return i;
        return -1;
    }

    /// Java's `lastIndexOf`.
    int lastIndexOf(T o)
    {
        for (int i = size() - 1; i >= 0; i--)
            if (javaEquals(get(i), o))
                return i;
        return -1;
    }

    override bool contains(T o)
    {
        return indexOf(o) >= 0;
    }

    /// Java's `subList`.
    List!T subList(int fromIndex, int toIndex)
    {
        if (fromIndex < 0 || toIndex > size() || fromIndex > toIndex)
            throw new IndexOutOfBoundsException("fromIndex: " ~ valueOf(
                    fromIndex) ~ ", toIndex: " ~ valueOf(toIndex) ~ ", size: " ~ valueOf(size()));
        auto result = new ArrayList!T();
        foreach (i; fromIndex .. toIndex)
            result.add(get(i));
        return result;
    }

    /// Java's `sort`.
    void sort(Comparator!T c)
    {
        auto items = toArray();
        if (c is null)
            stableSort(items, (T a, T b) => compareNatural(a, b));
        else
            stableSort(items, &c.compare);
        foreach (i, e; items)
            set(cast(int) i, e);
    }

    T getFirst()
    {
        if (size() == 0)
            throw new NoSuchElementException();
        return get(0);
    }

    T getLast()
    {
        if (size() == 0)
            throw new NoSuchElementException();
        return get(size() - 1);
    }

    override Iterator!T iterator()
    {
        return new ListIterator(this);
    }

    private static final class ListIterator : Iterator!T
    {
        private AbstractList!T list;
        private int cursor;
        private int last = -1;

        this(AbstractList!T list) pure nothrow @nogc
        {
            this.list = list;
        }

        bool hasNext()
        {
            return cursor < list.size();
        }

        T next()
        {
            if (cursor >= list.size())
                throw new NoSuchElementException();
            last = cursor;
            return list.get(cursor++);
        }

        void remove()
        {
            if (last < 0)
                throw new IllegalStateException();
            list.removeAt(last);
            cursor = last;
            last = -1;
        }
    }

    /// Java's `List.equals`: another list with equal elements in the same order.
    bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(List!T) o;
        if (that is null || that.size() != size())
            return false;
        foreach (i; 0 .. size())
            if (!javaEquals(get(i), that.get(i)))
                return false;
        return true;
    }

    /// Java's `List.hashCode`: `31 * h + hashCode(e)` over the elements, starting from 1.
    int hashCode()
    {
        int h = 1;
        foreach (i; 0 .. size())
            h = 31 * h + javaHashCode(get(i));
        return h;
    }

    override bool opEquals(Object o)
    {
        return equals(o);
    }

    override size_t toHash() @safe nothrow
    {
        try
            return cast(uint) hashCode();
        catch (Exception)
            return 0;
    }
}

/// Java's `Collections.EMPTY_LIST`: no fields, so one instance serves every caller (`emptyList`).
