/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.map;

import flint.engine.aot.any : Any;
import flint.engine.aot.descriptor : TypeKind;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals, statelessInstance;
import flint.java.lang : ClassCastException, IllegalArgumentException, IllegalStateException, IndexOutOfBoundsException, Iterable, NullPointerException, RuntimeException, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.stream : Stream;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
import flint.java.util.objects : Objects;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.rawmap : RawMap;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.collection : Collection;
import flint.java.util.list : List;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ArrayList, EmptyList, ImmutableList, UnmodifiableListIterator, isErasedListElement, isErasedElement, isListInterface, ErasedList, ErasedArrayList, ErasedUnmodifiableList, checkIndex;
import flint.java.util.hashset : HashSet, ErasedHashSet;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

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
    static void __flintEntries(Map!(K, V) self, out K[] keys, out V[] values)
    {
        if (self is null)
            return;
        keys = self.keySet().toArray();
        foreach (key; keys)
            values ~= self.get(key);
    }

    /// Descriptor builder hook: a new mutable map of the entries.
    static Map!(K, V) __flintFromEntries(K[] keys, V[] values)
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
    static Map!(K, V) copyOf(Map!(K, V) m)
    {
        auto result = new LinkedHashMap!(K, V)();
        result.putAll(m);
        result.freeze();
        return result;
    }
}

/// Java's `HashMap`. Iterates in insertion order (a rulebook deviation; Java's order is unspecified).
