/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.arrays;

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
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;

@safe:

struct Arrays
{
    /// A fixed-size list of `elements`: `set` writes through; adding or removing throws.
    static List!T asList(T)(T[] elements...)
    {
        return new FixedList!T(elements.dup);
    }

    /// `[a, b, c]`, or `"null"` for a null array.
    static string toString(T)(T[] a)
    {
        if (a is null)
            return "null";
        return new ImmutableList!T(a).toString();
    }
}

private final class FixedList(T) : AbstractList!T
{
    private T[] items;

    this(T[] items) pure nothrow @nogc
    {
        this.items = items;
    }

    override T get(int index)
    {
        checkIndex(index, cast(int) items.length);
        return items[index];
    }

    override T set(int index, T element)
    {
        checkIndex(index, cast(int) items.length);
        auto previous = items[index];
        items[index] = element;
        return previous;
    }

    override int size()
    {
        return cast(int) items.length;
    }

    override void sort(Comparator!T c)
    {
        if (c is null)
            stableSort(items, (T a, T b) => compareNatural(a, b));
        else
            stableSort(items, &c.compare);
    }
}

