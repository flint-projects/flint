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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/HashMap.java
 * Modified by the Flint authors.
 */
module flint.java.util.hashmap;

import flint.engine.aot.any : Any;
import flint.engine.aot.name : typeNameOf;
import flint.java.lang : IllegalArgumentException, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
import flint.java.util.objects : Objects;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.map : Map;

@safe:

class HashMap(K, V) : Map!(K, V)
{
    /// Descriptor hook: storage is private, not JSON properties.
    enum __flintOpaque = true;

    // A key and its value, side by side: a map's entries are one block, allocated on the first `put`.
    private static struct Entry
    {
        K key;
        V value;
    }

    // Entries in insertion order. The first `count_` slots are live; slots past them are cleared slots a `remove`
    // left, which the next `store` reuses, so appends keep the array's capacity (a shrunk slice would lose it).
    private Entry[] entries_;
    private size_t count_;
    // Each key's slot, built once the map outgrows `linearLimit`; a smaller map finds keys by scanning, so it
    // allocates no associative-array node per entry.
    private size_t[K] positions;
    private bool indexed;
    // Structural changes (an added or removed key), as Java's modCount: forEachAny fails on one mid-iteration.
    private uint modCount;
    private bool frozen;
    // What the first entry reserves: `reserved`, or the capacity a caller asked for (`HashMap(initialCapacity)`).
    private uint firstCapacity = reserved;

    // The capacity the first entry reserves by default: most maps hold up to six keys (a query's named parameters, Boot's
    // error attributes before the options remove some), and the collector's size classes round it up (seven
    // string-to-Any entries fit in 512 bytes, against 688 for the separate key and value arrays of eight this
    // replaced); a larger map grows by appending.
    private enum reserved = 6;
    // The size up to which keys are found by a linear scan: keys whose `==` is @safe (strings, numbers, plain
    // structs); class and interface keys use the table from the first entry, through the associative array's own
    // equality as before.
    private enum bool safeEquality = __traits(compiles, () @safe { K a, b; return a == b; });
    private enum linearLimit = safeEquality ? 8 : 0;

    /// An empty map.
    this() pure nothrow @nogc
    {
    }

    /// An empty map whose first entry reserves room for `initialCapacity` entries (at least one), as Java's
    /// `HashMap(int)` sizes its table: a map that will hold one key costs one entry's block. Throws
    /// `IllegalArgumentException` for a negative capacity, as Java does.
    this(int initialCapacity)
    {
        if (initialCapacity < 0)
            throw new IllegalArgumentException("Illegal initial capacity: " ~ valueOf(initialCapacity));
        firstCapacity = initialCapacity < 1 ? 1 : cast(uint) initialCapacity;
    }

    /// A map of `m`'s entries.
    this(Map!(K, V) m)
    {
        m.forEach((K k, V v) { store(k, v); });
    }

    /// A map of a D associative array's entries (the conversion of R10), in the array's iteration order.
    this(V[K] entries)
    {
        foreach (k, v; entries)
            store(k, v);
    }

    // The slot of `key`, or -1.
    private ptrdiff_t slotOf(K key)
    {
        if (indexed)
        {
            auto position = key in positions;
            return position is null ? -1 : cast(ptrdiff_t)*position;
        }
        static if (safeEquality)
            foreach (i, ref e; entries_[0 .. count_])
                if (e.key == key)
                    return cast(ptrdiff_t) i;
        return -1;
    }

    private V store(K key, V value)
    {
        const at = slotOf(key);
        if (at >= 0)
        {
            auto previous = entries_[at].value;
            entries_[at].value = value;
            return previous;
        }
        if (count_ == entries_.length)
        {
            if (entries_.length == 0)
                entries_.reserve(firstCapacity);
            entries_ ~= Entry(key, value);
        }
        else
            entries_[count_] = Entry(key, value);
        ++count_;
        ++modCount;
        if (indexed)
            positions[key] = count_ - 1;
        else if (count_ > linearLimit)
            index();
        return V.init;
    }

    // Build the slot table, once the map outgrows a linear scan.
    private void index()
    {
        foreach (i, ref e; entries_[0 .. count_])
            positions[e.key] = i;
        indexed = true;
    }

    // Rebuild the slot table after a reorder or an insertion at a position.
    private void reindex()
    {
        if (!indexed)
            return;
        positions = null;
        foreach (i, ref e; entries_[0 .. count_])
            positions[e.key] = i;
    }

    // Move the live slot at `from` to `to`.
    private void moveSlotTo(size_t from, size_t to)
    {
        if (from == to)
            return;
        auto moved = entries_[from];
        if (from > to)
            foreach_reverse (i; to + 1 .. from + 1)
                entries_[i] = entries_[i - 1];
        else
            foreach (i; from .. to)
                entries_[i] = entries_[i + 1];
        entries_[to] = moved;
        reindex();
    }

    // Insert a new slot at `at`.
    private void insertSlotAt(size_t at, K key, V value)
    {
        if (count_ == entries_.length)
        {
            if (entries_.length == 0)
                entries_.reserve(firstCapacity);
            entries_ ~= Entry.init;
        }
        else
            entries_[count_] = Entry.init;
        foreach_reverse (i; at + 1 .. count_ + 1)
            entries_[i] = entries_[i - 1];
        entries_[at] = Entry(key, value);
        ++count_;
        ++modCount;
        reindex();
    }

    /// The entry at `index` in encounter order, connected to this map.
    package(flint.java.util) MapEntry!(K, V) entryAt(int index)
    {
        return new MapEntry!(K, V)(entries_[index].key, entries_[index].value, this);
    }

    /// Insert `key`, or move it, to the front with value `value`; the previous value, or `V.init`.
    package(flint.java.util) V moveFirst(K key, V value)
    {
        checkModifiable();
        const at = slotOf(key);
        if (at < 0)
        {
            insertSlotAt(0, key, value);
            return V.init;
        }
        auto previous = entries_[at].value;
        entries_[at].value = value;
        moveSlotTo(cast(size_t) at, 0);
        return previous;
    }

    /// Insert `key`, or move it, to the end with value `value`; the previous value, or `V.init`.
    package(flint.java.util) V moveLast(K key, V value)
    {
        checkModifiable();
        const at = slotOf(key);
        if (at < 0)
        {
            store(key, value);
            return V.init;
        }
        auto previous = entries_[at].value;
        entries_[at].value = value;
        moveSlotTo(cast(size_t) at, count_ - 1);
        return previous;
    }

    // The live keys, copied: iteration reads values live but walks the keys it started with, as before.
    private K[] keysCopy()
    {
        auto keys = new K[count_];
        foreach (i, ref e; entries_[0 .. count_])
            keys[i] = e.key;
        return keys;
    }

    package(flint.java) void freeze() pure nothrow @nogc
    {
        frozen = true;
    }

    private void checkModifiable()
    {
        if (frozen)
            throw new UnsupportedOperationException();
    }

    /// Java's `size`.
    int size()
    {
        return cast(int) count_;
    }

    /// Java's `isEmpty`.
    bool isEmpty()
    {
        return count_ == 0;
    }

    /// Java's `containsKey`.
    bool containsKey(K key)
    {
        return slotOf(key) >= 0;
    }

    /// Java's `containsValue`.
    bool containsValue(V value)
    {
        foreach (ref e; entries_[0 .. count_])
            if (javaEquals(e.value, value))
                return true;
        return false;
    }

    /// Java's `get`.
    V get(K key)
    {
        const at = slotOf(key);
        return at < 0 ? V.init : entries_[at].value;
    }

    V getOrDefault(K key, V defaultValue)
    {
        const at = slotOf(key);
        return at < 0 ? defaultValue : entries_[at].value;
    }

    /// Java's `put`.
    V put(K key, V value)
    {
        checkModifiable();
        return store(key, value);
    }

    /// Java's `putIfAbsent`.
    V putIfAbsent(K key, V value)
    {
        const at = slotOf(key);
        if (at >= 0)
            return entries_[at].value;
        put(key, value);
        return V.init;
    }

    /// Java's `remove`.
    V remove(K key)
    {
        checkModifiable();
        const found = slotOf(key);
        if (found < 0)
            return V.init;
        const at = cast(size_t) found;
        auto previous = entries_[at].value;
        if (indexed)
            positions.remove(key);
        foreach (i; at + 1 .. count_)
        {
            entries_[i - 1] = entries_[i];
            if (indexed)
                positions[entries_[i - 1].key] = i - 1;
        }
        --count_;
        entries_[count_] = Entry.init; // the cleared slot holds no reference
        ++modCount;
        return previous;
    }

    /// Java's `putAll`.
    void putAll(Map!(K, V) m)
    {
        m.forEach((K k, V v) { put(k, v); });
    }

    /// Java's `clear`.
    void clear()
    {
        checkModifiable();
        entries_ = null;
        count_ = 0;
        positions = null;
        indexed = false;
        ++modCount;
    }

    /// Java's `keySet`.
    Set!K keySet()
    {
        auto result = new LinkedHashSet!K();
        foreach (ref e; entries_[0 .. count_])
            result.add(e.key);
        return result;
    }

    /// Java's `values`.
    Collection!V values()
    {
        auto result = new ArrayList!V(cast(int) count_);
        foreach (ref e; entries_[0 .. count_])
            result.add(e.value);
        return result;
    }

    /// Java's `entrySet`.
    Set!(MapEntry!(K, V)) entrySet()
    {
        auto result = new LinkedHashSet!(MapEntry!(K, V))();
        foreach (ref e; entries_[0 .. count_])
            result.add(new MapEntry!(K, V)(e.key, e.value, this));
        return result;
    }

    /// Java's `forEach`: each entry in iteration order, without copying the map. An action may replace values,
    /// but one that adds or removes a key gets `ConcurrentModificationException`, as Java's `HashMap.forEach` throws.
    void forEach(void delegate(K, V) @safe action)
    {
        const expected = modCount;
        foreach (i; 0 .. count_)
        {
            action(entries_[i].key, entries_[i].value);
            if (modCount != expected)
                throw new ConcurrentModificationException();
        }
    }

    /// Java's `computeIfAbsent`.
    V computeIfAbsent(K key, V delegate(K) @safe mappingFunction)
    {
        const at = slotOf(key);
        if (at >= 0 && !Objects.isNull(entries_[at].value))
            return entries_[at].value;
        auto value = mappingFunction(key);
        if (!Objects.isNull(value))
            put(key, value);
        return value;
    }

    /// Java's `merge`.
    V merge(K key, V value, V delegate(V, V) @safe remapping)
    {
        const at = slotOf(key);
        auto merged = at < 0 || Objects.isNull(entries_[at].value) ? value : remapping(entries_[at].value, value);
        put(key, merged);
        return merged;
    }

    /// Iterate as `foreach (key, value; map)`.
    int opApply(scope int delegate(K, V) @safe dg)
    {
        foreach (i, k; keysCopy())
            if (const result = dg(k, entries_[i].value))
                return result;
        return 0;
    }

    /// Java's `keysAsAny`.
    Any[] keysAsAny()
    {
        auto result = new Any[count_];
        foreach (i, ref e; entries_[0 .. count_])
            result[i] = Any.of(e.key);
        return result;
    }

    /// Each entry, boxed, in iteration order, without copying the map; stops at the visitor's first nonzero result
    /// and returns it. A visitor may replace values (and sees the new ones), but one that adds or removes a key
    /// gets `ConcurrentModificationException`, as Java's `HashMap.forEach` throws.
    int forEachAny(scope int delegate(ref Any key, ref Any value) @safe visit)
    {
        const expected = modCount;
        foreach (i; 0 .. count_)
        {
            auto key = Any.of(entries_[i].key);
            auto value = Any.of(entries_[i].value);
            const result = visit(key, value);
            if (modCount != expected)
                throw new ConcurrentModificationException();
            if (result)
                return result;
        }
        return 0;
    }

    Any getAny(Any key)
    {
        const at = slotOf(key.get!K);
        return at < 0 ? Any.init : Any.of(entries_[at].value);
    }

    /// Java's `putAny`.
    void putAny(Any key, Any value)
    {
        put(key.get!K, value.get!V);
    }

    /// Java's `keyTypeName`.
    string keyTypeName()
    {
        return typeNameOf!K;
    }

    /// Java's `valueTypeName`.
    string valueTypeName()
    {
        return typeNameOf!V;
    }

    /// Java's `Map.equals`: another map with the same mappings.
    bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(Map!(K, V)) o;
        if (that is null || that.size() != size())
            return false;
        foreach (ref e; entries_[0 .. count_])
            if (!that.containsKey(e.key) || !javaEquals(that.get(e.key), e.value))
                return false;
        return true;
    }

    /// Java's `Map.hashCode`: the sum of the entries' hash codes.
    int hashCode()
    {
        int h;
        foreach (ref e; entries_[0 .. count_])
            h += javaHashCode(e.key) ^ javaHashCode(e.value);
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

    /// `{k1=v1, k2=v2}`.
    override string toString()
    {
        string result = "{";
        foreach (i, ref e; entries_[0 .. count_])
        {
            if (i)
                result ~= ", ";
            result ~= valueOf(e.key) ~ "=" ~ valueOf(e.value);
        }
        return result ~ "}";
    }
}

/// Java's `LinkedHashMap`: a `HashMap` that iterates in insertion order.
