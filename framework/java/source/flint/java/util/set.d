/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.set;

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
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ArrayList, EmptyList, ImmutableList, UnmodifiableListIterator, isErasedListElement, isErasedElement, isListInterface, ErasedList, ErasedArrayList, ErasedUnmodifiableList, checkIndex;
import flint.java.util.hashset : HashSet, ErasedHashSet;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

interface Set(T) : Collection!T
{
    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the elements.
    static T[] __flintElements(Set!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable set of `items`.
    static Set!T __flintFromElements(T[] items)
    {
        return new LinkedHashSet!T(items);
    }

    /// An unmodifiable set of `elements`. Throws `IllegalArgumentException` on a duplicate, as Java does.
    static Set!T of(T[] elements...)
    {
        auto result = new LinkedHashSet!T();
        foreach (e; elements)
            if (!result.add(e))
                throw new IllegalArgumentException("duplicate element: " ~ valueOf(e));
        result.freeze();
        return result;
    }

    /// An unmodifiable copy of `c`, without duplicates.
    static Set!T copyOf(Collection!T c)
    {
        auto result = new LinkedHashSet!T(c);
        result.freeze();
        return result;
    }
}

/// Java's `AbstractCollection`: everything but storage, iteration and `size`.
