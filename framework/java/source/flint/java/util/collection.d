/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.collection;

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
import flint.java.util.list : List;
import flint.java.util.set : Set;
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

// ---------------------------------------------------------------------------------------------------------------
// Collection, List, Set (R10)

/// Java's `Collection`.
interface Collection(T) : Iterable!T, RawCollection
{
    /// Descriptor hooks: a collection of `T`.
    alias __flintElementType = T;

    /// Whether there are no elements.
    bool isEmpty();
    /// Whether an element equals `o`.
    bool contains(T o);
    /// Whether every element of `c` is contained.
    bool containsAll(Collection!T c);
    /// Add `e`; whether the collection changed.
    bool add(T e);
    /// Remove one element equal to `o`; whether the collection changed.
    bool remove(T o);
    /// Add every element of `c`; whether the collection changed.
    bool addAll(Collection!T c);
    /// Remove every element contained in `c`; whether the collection changed.
    bool removeAll(Collection!T c);
    /// Keep only elements contained in `c`; whether the collection changed.
    bool retainAll(Collection!T c);
    /// Remove every element matching `filter`; whether the collection changed.
    bool removeIf(bool delegate(T) @safe filter);
    /// The elements, in iteration order, as a new D array.
    T[] toArray();

    /// A sequential stream of the elements. A template (non-virtual, instantiated only where it is called), so a
    /// `Collection!T` does not instantiate `Stream!T` and its operations for every element type (playbook B-1).
    Stream!T stream()()
    {
        return Stream!T.ofArray(toArray());
    }

    /// Java's `equals` (declared so it can be called through the interface).
    bool equals(Object o);
    /// Java's `hashCode`.
    int hashCode();
    /// `[a, b, c]`.
    string toString();
}

/// Java's `List`: an ordered collection with positional access.
