/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.mapentry;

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
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Map (R10, R13: Map.Entry is hoisted as MapEntry and aliased back)

/// Java's `Map.Entry`, hoisted out of `Map` (R13).
class MapEntry(K, V)
{
    private K key_;
    private V value_;
    private Map!(K, V) owner;

    /// An entry of `owner`; `setValue` writes through to it when it is not null.
    this(K key, V value, Map!(K, V) owner = null) pure nothrow @nogc
    {
        key_ = key;
        value_ = value;
        this.owner = owner;
    }

    /// The key.
    K getKey()
    {
        return key_;
    }

    /// The value.
    V getValue()
    {
        return value_;
    }

    /// Replace the value, in the map too; the previous value.
    V setValue(V value)
    {
        auto previous = value_;
        value_ = value;
        if (owner !is null)
            owner.put(key_, value);
        return previous;
    }

    /// Equal keys and equal values.
    override bool opEquals(Object o)
    {
        auto that = cast(MapEntry!(K, V)) o;
        return that !is null && javaEquals(that.key_, key_) && javaEquals(that.value_, value_);
    }

    /// Java's `Map.Entry.hashCode`: `hashCode(key) ^ hashCode(value)`.
    override size_t toHash() @safe nothrow
    {
        try
            return cast(uint)(javaHashCode(key_) ^ javaHashCode(value_));
        catch (Exception)
            return 0;
    }

    /// `key=value`.
    override string toString()
    {
        return valueOf(key_) ~ "=" ~ valueOf(value_);
    }
}

/// Java's `Map`.
