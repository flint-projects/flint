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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/LinkedHashMap.java
 * Modified by the Flint authors.
 */
module flint.java.util.linkedhashmap;

import flint.engine.aot.any : Any;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.map : Map;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.sequencedcollection : SequencedCollection;
import flint.java.util.sequencedset : SequencedSet;
import flint.java.lang : UnsupportedOperationException;
import flint.java.util.sequencedmap : SequencedMap, SnapshotCollectionView, SnapshotSetView;
import flint.java.util.hashmap : HashMap;

@safe:

/// Java's `LinkedHashMap`: a map with a well-defined, reversible encounter order.
class LinkedHashMap(K, V) : HashMap!(K, V), SequencedMap!(K, V)
{
    /// An empty map.
    this() pure nothrow @nogc
    {
    }

    /// An empty map with room for `initialCapacity` entries on its first insert (`HashMap(int)`).
    this(int initialCapacity)
    {
        super(initialCapacity);
    }

    /// A map of `m`'s entries.
    this(Map!(K, V) m)
    {
        super(m);
    }

    /// Java's default methods: the entry operations and the sequenced views.
    mixin SequencedMap!(K, V).Defaults;

    /// Insert `k`, or move it, to the front; the previous value, or `V.init`.
    override V putFirst(K k, V v)
    {
        return moveFirst(k, v);
    }

    /// Insert `k`, or move it, to the end; the previous value, or `V.init`.
    override V putLast(K k, V v)
    {
        return moveLast(k, v);
    }

    /// A reverse-ordered live view of this map.
    override SequencedMap!(K, V) reversed()
    {
        return new ReversedMap!(K, V)(this);
    }
}

/++
The reverse-ordered live view `LinkedHashMap.reversed` returns: every read and write goes through the base map with
the encounter order inverted, and `reversed()` is the base map itself.
+/
private final class ReversedMap(K, V) : SequencedMap!(K, V)
{
    private LinkedHashMap!(K, V) base;

    this(LinkedHashMap!(K, V) base) pure nothrow @nogc
    {
        this.base = base;
    }

    override int size()
    {
        return base.size();
    }

    override bool isEmpty()
    {
        return base.isEmpty();
    }

    override bool containsKey(K key)
    {
        return base.containsKey(key);
    }

    override bool containsValue(V value)
    {
        return base.containsValue(value);
    }

    override V get(K key)
    {
        return base.get(key);
    }

    override V getOrDefault(K key, V defaultValue)
    {
        return base.getOrDefault(key, defaultValue);
    }

    override V put(K key, V value)
    {
        return base.put(key, value);
    }

    override V putIfAbsent(K key, V value)
    {
        return base.putIfAbsent(key, value);
    }

    override V remove(K key)
    {
        return base.remove(key);
    }

    override void putAll(Map!(K, V) m)
    {
        base.putAll(m);
    }

    override void clear()
    {
        base.clear();
    }

    override Set!K keySet()
    {
        auto keys = base.keySet().toArray();
        auto result = new LinkedHashSet!K();
        foreach_reverse (key; keys)
            result.add(key);
        return result;
    }

    override Collection!V values()
    {
        auto entries = base.entrySet().toArray();
        auto result = new ArrayList!V(cast(int) entries.length);
        foreach_reverse (entry; entries)
            result.add(base.get(entry.getKey()));
        return result;
    }

    override Set!(MapEntry!(K, V)) entrySet()
    {
        auto entries = base.entrySet().toArray();
        auto result = new LinkedHashSet!(MapEntry!(K, V))();
        foreach_reverse (entry; entries)
            result.add(new MapEntry!(K, V)(entry.getKey(), base.get(entry.getKey()), base));
        return result;
    }

    override void forEach(void delegate(K, V) @safe action)
    {
        auto entries = base.entrySet().toArray();
        foreach_reverse (entry; entries)
            action(entry.getKey(), base.get(entry.getKey()));
    }

    override bool equals(Object o)
    {
        return base.equals(o);
    }

    override int hashCode()
    {
        return base.hashCode();
    }

    override string toString()
    {
        string result = "{";
        bool first = true;
        auto entries = base.entrySet().toArray();
        foreach_reverse (entry; entries)
        {
            if (!first)
                result ~= ", ";
            first = false;
            result ~= entry.toString();
        }
        return result ~ "}";
    }

    override V computeIfAbsent(K key, V delegate(K) @safe mappingFunction)
    {
        return base.computeIfAbsent(key, mappingFunction);
    }

    override V merge(K key, V value, V delegate(V, V) @safe remapping)
    {
        return base.merge(key, value, remapping);
    }

    override SequencedMap!(K, V) reversed()
    {
        return base;
    }

    /// Java's default methods for the entry and view operations.
    mixin SequencedMap!(K, V).Defaults;

    /// Insert `k`, or move it, to the front of the view (the base map's end).
    override V putFirst(K k, V v)
    {
        return base.putLast(k, v);
    }

    /// Insert `k`, or move it, to the end of the view (the base map's front).
    override V putLast(K k, V v)
    {
        return base.putFirst(k, v);
    }

    override Any[] keysAsAny()
    {
        auto keys = base.keySet().toArray();
        auto result = new Any[keys.length];
        foreach (i; 0 .. keys.length)
            result[i] = Any.of(keys[$ - 1 - i]);
        return result;
    }

    override int forEachAny(scope int delegate(ref Any key, ref Any value) @safe visit)
    {
        auto keys = base.keySet().toArray();
        foreach_reverse (key; keys)
        {
            auto boxedKey = Any.of(key);
            auto boxedValue = Any.of(base.get(key));
            const result = visit(boxedKey, boxedValue);
            if (result)
                return result;
        }
        return 0;
    }

    override Any getAny(Any key)
    {
        return base.getAny(key);
    }

    override void putAny(Any key, Any value)
    {
        base.putAny(key, value);
    }

    override string keyTypeName()
    {
        return base.keyTypeName();
    }

    override string valueTypeName()
    {
        return base.valueTypeName();
    }
}
