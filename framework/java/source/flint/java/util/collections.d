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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Collections.java
 * Modified by the Flint authors.
 */
module flint.java.util.collections;

import flint.engine.aot.name : CanonicalName;
import flint.engine.aot.objects : statelessInstance;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator;
import flint.java.util.list : List;
import flint.java.util.set : Set;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : EmptyList, ImmutableList, UnmodifiableListIterator,
    isErasedListElement, ErasedUnmodifiableList;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.map : Map;
import flint.java.util.linkedhashmap : LinkedHashMap;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Collections, Arrays

/// Java's `Collections` statics.
@CanonicalName("flint.java.util.Collections")
struct Collections
{
    /// An empty unmodifiable list: one shared instance per element type, as Java's `EMPTY_LIST` is one object.
    static List!T emptyList(T)()
    {
        return statelessInstance!(EmptyList!T)();
    }

    /// An empty unmodifiable set.
    static Set!T emptySet(T)()
    {
        auto result = new LinkedHashSet!T();
        result.freeze();
        return result;
    }

    /// An empty unmodifiable map.
    static Map!(K, V) emptyMap(K, V)()
    {
        auto result = new LinkedHashMap!(K, V)();
        result.freeze();
        return result;
    }

    /// An unmodifiable list of one element.
    static List!T singletonList(T)(T o)
    {
        return new ImmutableList!T([o]);
    }

    /// An unmodifiable set of one element.
    static Set!T singleton(T)(T o)
    {
        return Set!T.of(o);
    }

    /// An unmodifiable view of `list`: reads see its changes, writes throw.
    static List!T unmodifiableList(T)(List!T list)
    {
        static if (isErasedListElement!T)
            return new ErasedUnmodifiableList!T(list);
        else
            return new UnmodifiableList!T(list);
    }

    /// An unmodifiable snapshot of `set`.
    static Set!T unmodifiableSet(T)(Set!T set)
    {
        return Set!T.copyOf(set);
    }

    /// An unmodifiable snapshot of `map`.
    static Map!(K, V) unmodifiableMap(K, V)(Map!(K, V) map)
    {
        return Map!(K, V).copyOf(map);
    }

    /// Sort `list` by the natural ordering (stable).
    static void sort(T)(List!T list)
    {
        list.sort(null);
    }

    /// Sort `list` with `c` (stable).
    static void sort(T)(List!T list, Comparator!T c)
    {
        list.sort(c);
    }

    /// Reverse `list` in place.
    static void reverse(T)(List!T list)
    {
        auto items = list.toArray();
        foreach (i, e; items)
            list.set(cast(int)(items.length - (i + 1)), e);
    }
}

private final class UnmodifiableList(T) if (!isErasedListElement!T) : AbstractList!T
{
    private List!T backing;

    this(List!T backing) pure nothrow @nogc
    {
        this.backing = backing;
    }

    override T get(int index)
    {
        return backing.get(index);
    }

    override int size()
    {
        return backing.size();
    }

    override Iterator!T iterator()
    {
        return new UnmodifiableListIterator!T(backing.iterator());
    }

    override bool remove(T o)
    {
        throw new UnsupportedOperationException();
    }

    override void clear()
    {
        throw new UnsupportedOperationException();
    }

    override bool removeIf(bool delegate(T) @safe filter)
    {
        throw new UnsupportedOperationException();
    }
}

/// Java's `Arrays` statics.
