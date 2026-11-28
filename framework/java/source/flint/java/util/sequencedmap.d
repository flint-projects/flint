/*
 * Copyright (c) 2021, 2023, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/SequencedMap.java
 * Modified by the Flint authors.
 */
module flint.java.util.sequencedmap;

import flint.engine.aot.objects : objectToHash;
import flint.java.lang : UnsupportedOperationException;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.iterator : Iterator;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.map : Map;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractset : AbstractSet;
import flint.java.util.sequencedcollection : SequencedCollection;
import flint.java.util.sequencedset : SequencedSet;

@safe:

/++
Java's `SequencedMap`: a `Map` with a well-defined encounter order, operations at both ends and a reversible view.
Mix in `Defaults` for Java's default methods (rule R3). Flint's `keySet`, `values` and `entrySet` return snapshots
(the `flint.java.util` deviation), so the view methods return snapshot views of those collections.
+/
interface SequencedMap(K, V) : Map!(K, V)
{
    /// A reverse-ordered view of this map.
    SequencedMap!(K, V) reversed();

    /// The first key-value mapping, or null when empty; an unmodifiable copy, as Java's.
    MapEntry!(K, V) firstEntry();
    /// The last key-value mapping, or null when empty; an unmodifiable copy, as Java's.
    MapEntry!(K, V) lastEntry();
    /// Remove and return the first mapping, or null when empty.
    MapEntry!(K, V) pollFirstEntry();
    /// Remove and return the last mapping, or null when empty.
    MapEntry!(K, V) pollLastEntry();
    /// Add or move `k` to the first position, with value `v`; the previous value, or `V.init`.
    V putFirst(K k, V v);
    /// Add or move `k` to the last position, with value `v`; the previous value, or `V.init`.
    V putLast(K k, V v);
    /// A sequenced set view of `keySet`.
    SequencedSet!K sequencedKeySet();
    /// A sequenced collection view of `values`.
    SequencedCollection!V sequencedValues();
    /// A sequenced set view of `entrySet`.
    SequencedSet!(MapEntry!(K, V)) sequencedEntrySet();

    /// Java's default methods (rule R3).
    mixin template Defaults()
    {
        /// Java's default: the first entry of `entrySet`, as an unmodifiable copy.
        MapEntry!(K, V) firstEntry()
        {
            auto entries = this.entrySet().toArray();
            return entries.length == 0 ? null : new MapEntry!(K, V)(entries[0].getKey(), entries[0].getValue());
        }

        /// Java's default: the first entry of the reversed view, as an unmodifiable copy.
        MapEntry!(K, V) lastEntry()
        {
            auto entries = this.reversed().entrySet().toArray();
            return entries.length == 0 ? null : new MapEntry!(K, V)(entries[0].getKey(), entries[0].getValue());
        }

        /// Java's default: remove the first entry.
        MapEntry!(K, V) pollFirstEntry()
        {
            auto entry = firstEntry();
            if (entry !is null)
                this.remove(entry.getKey());
            return entry;
        }

        /// Java's default: remove the last entry.
        MapEntry!(K, V) pollLastEntry()
        {
            auto entry = lastEntry();
            if (entry !is null)
                this.remove(entry.getKey());
            return entry;
        }

        /// Java's default: `UnsupportedOperationException`.
        V putFirst(K k, V v)
        {
            throw new UnsupportedOperationException();
        }

        /// Java's default: `UnsupportedOperationException`.
        V putLast(K k, V v)
        {
            throw new UnsupportedOperationException();
        }

        /// Java's default: a sequenced view of `keySet`.
        SequencedSet!K sequencedKeySet()
        {
            return new SnapshotSetView!K(this.keySet(), false);
        }

        /// Java's default: a sequenced view of `values`.
        SequencedCollection!V sequencedValues()
        {
            return new SnapshotCollectionView!V(this.values(), false);
        }

        /// Java's default: a sequenced view of `entrySet`.
        SequencedSet!(MapEntry!(K, V)) sequencedEntrySet()
        {
            return new SnapshotSetView!(MapEntry!(K, V))(this.entrySet(), false);
        }
    }
}

/// The elements of a snapshot in encounter order, or its reverse.
private final class SnapshotIterator(T) : Iterator!T
{
    private T[] items;
    private int index;
    private int step;
    private bool canRemove;

    this(T[] items, bool descending) pure nothrow @nogc
    {
        this.items = items;
        if (descending)
        {
            index = cast(int) items.length - 1;
            step = -1;
        }
        else
            step = 1;
    }

    bool hasNext() pure nothrow @nogc
    {
        return index >= 0 && index < items.length;
    }

    T next()
    {
        if (!hasNext())
            throw new NoSuchElementException();
        canRemove = true;
        auto e = items[index];
        index += step;
        return e;
    }

    void remove()
    {
        throw new UnsupportedOperationException();
    }
}

/// A sequenced view of a snapshot collection: its elements in encounter order, or its reverse.
package(flint.java.util) final class SnapshotCollectionView(T) : AbstractCollection!T, SequencedCollection!T
{
    private Collection!T base;
    private bool descending;

    this(Collection!T base, bool descending) pure nothrow @nogc
    {
        this.base = base;
        this.descending = descending;
    }

    override int size()
    {
        return base.size();
    }

    override bool contains(T o)
    {
        return base.contains(o);
    }

    override Iterator!T iterator()
    {
        return new SnapshotIterator!T(base.toArray(), descending);
    }

    override bool add(T e)
    {
        throw new UnsupportedOperationException();
    }

    override bool remove(T o)
    {
        return base.remove(o);
    }

    override bool removeIf(bool delegate(T) @safe filter)
    {
        return base.removeIf(filter);
    }

    override void clear()
    {
        base.clear();
    }

    /// A view is not equal to another object, as Java's `SequencedMap.sequencedValues` view.
    override bool equals(Object o)
    {
        return o is this;
    }

    /// The view's own identity hash, as Java's inherited `Object.hashCode`.
    override int hashCode()
    {
        return cast(int) objectToHash(this);
    }

    override void addFirst(T e)
    {
        throw new UnsupportedOperationException();
    }

    override void addLast(T e)
    {
        throw new UnsupportedOperationException();
    }

    override T getFirst()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        return descending ? items[$ - 1] : items[0];
    }

    override T getLast()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        return descending ? items[0] : items[$ - 1];
    }

    override T removeFirst()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = descending ? items[$ - 1] : items[0];
        base.remove(e);
        return e;
    }

    override T removeLast()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = descending ? items[0] : items[$ - 1];
        base.remove(e);
        return e;
    }

    override SequencedCollection!T reversed()
    {
        return new SnapshotCollectionView!T(base, !descending);
    }
}

/// A sequenced set view of a snapshot set: its elements in encounter order, or its reverse.
package(flint.java.util) final class SnapshotSetView(T) : AbstractSet!T, SequencedSet!T
{
    private Set!T base;
    private bool descending;

    this(Set!T base, bool descending) pure nothrow @nogc
    {
        this.base = base;
        this.descending = descending;
    }

    override int size()
    {
        return base.size();
    }

    override bool contains(T o)
    {
        return base.contains(o);
    }

    override Iterator!T iterator()
    {
        return new SnapshotIterator!T(base.toArray(), descending);
    }

    override bool add(T e)
    {
        throw new UnsupportedOperationException();
    }

    override bool remove(T o)
    {
        return base.remove(o);
    }

    override bool removeAll(Collection!T c)
    {
        return base.removeAll(c);
    }

    override bool isSet()
    {
        return true;
    }

    override void addFirst(T e)
    {
        throw new UnsupportedOperationException();
    }

    override void addLast(T e)
    {
        throw new UnsupportedOperationException();
    }

    override T getFirst()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        return descending ? items[$ - 1] : items[0];
    }

    override T getLast()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        return descending ? items[0] : items[$ - 1];
    }

    override T removeFirst()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = descending ? items[$ - 1] : items[0];
        base.remove(e);
        return e;
    }

    override T removeLast()
    {
        auto items = base.toArray();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = descending ? items[0] : items[$ - 1];
        base.remove(e);
        return e;
    }

    override SequencedSet!T reversed()
    {
        return new SnapshotSetView!T(base, !descending);
    }
}
