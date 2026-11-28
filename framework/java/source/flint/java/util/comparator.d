/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.comparator;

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
import flint.java.util.arrays : Arrays;

@safe:

interface Comparator(T)
{
    /// Negative, zero or positive as `a` orders before, with or after `b`.
    int compare(T a, T b);

    /// The `compare` method as a delegate.
    final int delegate(T, T) @safe asDelegate()
    {
        return &compare;
    }

    /// The reverse ordering.
    final Comparator!T reversed()
    {
        auto self = this;
        return of((T a, T b) => self.compare(b, a));
    }

    /// This ordering, then `other` for ties.
    final Comparator!T thenComparing(Comparator!T other)
    {
        auto self = this;
        return of((T a, T b) {
            const first = self.compare(a, b);
            return first != 0 ? first : other.compare(a, b);
        });
    }

    /// This ordering, then the natural ordering of `keyExtractor`'s result for ties.
    Comparator!T thenComparing(U)(U delegate(T) @safe keyExtractor)
    {
        return thenComparing(comparing!U(keyExtractor));
    }

    /// A `Comparator` calling `dg`.
    static Comparator!T of(int delegate(T, T) @safe dg)
    {
        return new DelegateComparator!T(dg);
    }

    /// The natural ordering: `compareTo` when `T` declares it, else `<`.
    static Comparator!T naturalOrder()
    {
        return of((T a, T b) => compareNatural(a, b));
    }

    /// The reverse of the natural ordering.
    static Comparator!T reverseOrder()
    {
        return of((T a, T b) => compareNatural(b, a));
    }

    /// Order by the natural ordering of `keyExtractor`'s result.
    static Comparator!T comparing(U)(U delegate(T) @safe keyExtractor)
    {
        return of((T a, T b) => compareNatural(keyExtractor(a), keyExtractor(b)));
    }

    /// Order by `keyExtractor`'s result under `keyComparator`.
    static Comparator!T comparing(U)(U delegate(T) @safe keyExtractor, Comparator!U keyComparator)
    {
        return of((T a, T b) => keyComparator.compare(keyExtractor(a), keyExtractor(b)));
    }

    /// Order by an `int` key.
    static Comparator!T comparingInt(int delegate(T) @safe keyExtractor)
    {
        return of((T a, T b) => compareNatural(keyExtractor(a), keyExtractor(b)));
    }

    /// Nulls first, then `comparator`.
    static Comparator!T nullsFirst(Comparator!T comparator)
    {
        return of((T a, T b) => compareNulls(a, b, comparator, -1));
    }

    /// Nulls last, then `comparator`.
    static Comparator!T nullsLast(Comparator!T comparator)
    {
        return of((T a, T b) => compareNulls(a, b, comparator, 1));
    }
}

private final class DelegateComparator(T) : Comparator!T
{
    private int delegate(T, T) @safe dg;

    this(int delegate(T, T) @safe dg) pure nothrow @nogc
    {
        this.dg = dg;
    }

    int compare(T a, T b)
    {
        return dg(a, b);
    }
}

private int compareNulls(T)(T a, T b, Comparator!T comparator, int nullOrder)
{
    const aNull = Objects.isNull(a), bNull = Objects.isNull(b);
    if (aNull || bNull)
        return aNull == bNull ? 0 : (aNull ? nullOrder : -nullOrder);
    return comparator is null ? 0 : comparator.compare(a, b);
}

/// The natural ordering of two values: `compareTo` when declared, else `<`. Strings compare by UTF-8 bytes, which
/// orders as code points (rulebook R14: Java compares UTF-16 units, which differs only around U+E000-U+FFFF against
/// supplementary characters).
int compareNatural(T)(T a, T b)
{
    static if (__traits(hasMember, T, "compareTo"))
        return a.compareTo(b);
    else static if (__traits(compiles, ()@safe { T x, y; return x < y; }))
        return a < b ? -1 : (b < a ? 1 : 0);
    else
        throw new ClassCastException("class " ~ typeNameOf!T ~ " cannot be cast to class java.lang.Comparable");
}

/// A stable merge sort (Java's `List.sort` is stable). When `compare` throws, `items` still holds every element and
/// equal elements keep their input order, so sorting again gives the same result as an uninterrupted sort.
void stableSort(T)(T[] items, scope int delegate(T, T) @safe compare)
{
    if (items.length < 2)
        return;
    auto buffer = new T[items.length];
    mergeSort(items, buffer, compare);
}

private void mergeSort(T)(T[] items, T[] buffer, scope int delegate(T, T) @safe compare)
{
    if (items.length < 2)
        return;
    if (items.length <= 8)
    {
        foreach (i; 1 .. items.length)
        {
            // Swap rather than shift, so a throwing compare leaves every element in place.
            for (size_t j = i; j > 0 && compare(items[j - 1], items[j]) > 0; j--)
            {
                auto moved = items[j];
                items[j] = items[j - 1];
                items[j - 1] = moved;
            }
        }
        return;
    }
    const middle = items.length / 2;
    mergeSort(items[0 .. middle], buffer[0 .. middle], compare);
    mergeSort(items[middle .. $], buffer[middle .. items.length], compare);
    size_t left, right = middle, output;
    while (left < middle && right < items.length)
        buffer[output++] = compare(items[right], items[left]) < 0 ? items[right++] : items[left++];
    while (left < middle)
        buffer[output++] = items[left++];
    while (right < items.length)
        buffer[output++] = items[right++];
    items[] = buffer[0 .. items.length];
}

