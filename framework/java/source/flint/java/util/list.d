/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.list;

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

interface List(T) : Collection!T
{
    /// The element at `index`. Throws `IndexOutOfBoundsException`.
    T get(int index);
    /// Replace the element at `index`; the previous element.
    T set(int index, T element);
    /// Insert `element` at `index`.
    void add(int index, T element);
    /// Remove the element at `index`; the removed element.
    T removeAt(int index);
    /// The first index of an element equal to `o`, or -1.
    int indexOf(T o);
    /// The last index of an element equal to `o`, or -1.
    int lastIndexOf(T o);
    /// The elements from `fromIndex` (inclusive) to `toIndex` (exclusive), as a new list.
    List!T subList(int fromIndex, int toIndex);
    /// Sort in place with `c` (stable); null sorts by the natural ordering.
    void sort(Comparator!T c);
    /// The first element. Throws `NoSuchElementException` when empty.
    T getFirst();
    /// The last element. Throws `NoSuchElementException` when empty.
    T getLast();

    static if (!is(T : int))
    {
        /// Java's `List.remove(int index)`.
        final T remove(int index)
        {
            return removeAt(index);
        }
    }

    // Bring Collection's remove(T) into the same overload set.
    alias remove = Collection!T.remove;
    alias add = Collection!T.add;

    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the elements.
    static T[] __flintElements(List!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable list of `items`.
    static List!T __flintFromElements(T[] items)
    {
        return new ArrayList!T(items);
    }

    /// An unmodifiable list of `elements`. With none, one shared empty list per element type, as Java's
    /// `List.of()` returns its one `EMPTY_LIST`.
    static List!T of(T[] elements...)
    {
        if (elements.length == 0)
            return Collections.emptyList!T();
        static if (isListInterface!T)
            return new ImmutableList!T(elements);
        else
            return new ImmutableList!T(elements.dup);
    }

    /// An unmodifiable copy of `c`.
    static List!T copyOf(Collection!T c)
    {
        return new ImmutableList!T(c.toArray());
    }
}

/// Java's `Set`: a collection without duplicates.
