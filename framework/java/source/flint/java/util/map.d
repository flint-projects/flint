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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Map.java
 * Modified by the Flint authors.
 */
module flint.java.util.map;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.string : valueOf;
import flint.java.util.rawmap : RawMap;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.linkedhashmap : LinkedHashMap;

@safe:

@CanonicalName("flint.java.util.Map")
interface Map(K, V) : RawMap
{
    /// Descriptor hooks: a map from `K` to `V`.
    alias __flintElementType = V;
    /// ditto
    alias __flintKeyType = K;
    /// `Map.Entry` (R13).
    alias Entry = MapEntry!(K, V);

    /// Whether there are no entries.
    bool isEmpty();
    /// Whether `key` is mapped.
    bool containsKey(K key);
    /// Whether some key maps to `value`.
    bool containsValue(V value);
    /// The value for `key`; `V.init` (null for references and strings) when absent.
    V get(K key);
    /// The value for `key`, or `defaultValue` when absent.
    V getOrDefault(K key, V defaultValue);
    /// Map `key` to `value`; the previous value, or `V.init`.
    V put(K key, V value);
    /// Map `key` to `value` unless it is mapped; the existing value, or `V.init`.
    V putIfAbsent(K key, V value);
    /// Remove `key`; the previous value, or `V.init`.
    V remove(K key);
    /// Copy every entry of `m`.
    void putAll(Map!(K, V) m);
    /// Remove every entry.
    void clear();
    /// The keys, as a snapshot set in iteration order.
    Set!K keySet();
    /// The values, as a snapshot collection in iteration order.
    Collection!V values();
    /// The entries, as a snapshot set in iteration order; `setValue` writes through.
    Set!(MapEntry!(K, V)) entrySet();
    /// Call `action` for each entry.
    void forEach(void delegate(K, V) @safe action);
    /// Java's `equals` (declared so it can be called through the interface).
    bool equals(Object o);
    /// Java's `hashCode`.
    int hashCode();
    /// `{k1=v1, k2=v2}`.
    string toString();
    /// The value for `key`, computing and storing it with `mappingFunction` when absent.
    V computeIfAbsent(K key, V delegate(K) @safe mappingFunction);
    /// Store `value`, or `remapping(old, value)` when `key` is mapped.
    V merge(K key, V value, V delegate(V, V) @safe remapping);

    /// Descriptor builder hook (`flint.engine.aot.descriptor`): keys and values in iteration order.
    static void __flintEntries()(Map!(K, V) self, out K[] keys, out V[] values)
    {
        if (self is null)
            return;
        keys = self.keySet().toArray();
        foreach (key; keys)
            values ~= self.get(key);
    }

    /// Descriptor builder hook: a new mutable map of the entries.
    static Map!(K, V) __flintFromEntries()(K[] keys, V[] values)
    {
        auto result = new LinkedHashMap!(K, V)();
        foreach (i, key; keys)
            result.put(key, values[i]);
        return result;
    }

    /// An unmodifiable map of alternating keys and values.
    static Map!(K, V) of(Args...)(Args keysAndValues)
    {
        static assert(Args.length % 2 == 0, "Map.of takes keys and values in pairs");
        auto result = new LinkedHashMap!(K, V)();
        static foreach (i; 0 .. Args.length / 2)
        {
            if (result.containsKey(keysAndValues[2 * i]))
                throw new IllegalArgumentException("duplicate key: " ~ valueOf(keysAndValues[2 * i]));
            result.put(keysAndValues[2 * i], keysAndValues[2 * i + 1]);
        }
        result.freeze();
        return result;
    }

    /// An unmodifiable copy of `m`.
    static Map!(K, V) copyOf()(Map!(K, V) m)
    {
        auto result = new LinkedHashMap!(K, V)();
        result.putAll(m);
        result.freeze();
        return result;
    }
}

/// Java's `HashMap`. Iterates in insertion order (a rulebook deviation; Java's order is unspecified).
