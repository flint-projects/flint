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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Arrays.java
 * Modified by the Flint authors.
 */
module flint.java.util.arrays;

import flint.engine.aot.name : CanonicalName;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.list : List;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ImmutableList, checkIndex;

@safe:

@CanonicalName("flint.java.util.Arrays")
struct Arrays
{
    /// A fixed-size list of `elements`: `set` writes through; adding or removing throws.
    static List!T asList(T)(T[] elements...)
    {
        return new FixedList!T(elements.dup);
    }

    /// `[a, b, c]`, or `"null"` for a null array.
    static string toString(T)(T[] a)
    {
        if (a is null)
            return "null";
        return new ImmutableList!T(a).toString();
    }
}

private final class FixedList(T) : AbstractList!T
{
    private T[] items;

    this(T[] items) pure nothrow @nogc
    {
        this.items = items;
    }

    override T get(int index)
    {
        checkIndex(index, cast(int) items.length);
        return items[index];
    }

    override T set(int index, T element)
    {
        checkIndex(index, cast(int) items.length);
        auto previous = items[index];
        items[index] = element;
        return previous;
    }

    override int size()
    {
        return cast(int) items.length;
    }

    override void sort(Comparator!T c)
    {
        if (c is null)
            stableSort(items, (T a, T b) => compareNatural(a, b));
        else
            stableSort(items, &c.compare);
    }
}
