/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.abstractcollection;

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

abstract class AbstractCollection(T) : Collection!T
{
    /// Java's `iterator`.
    abstract Iterator!T iterator();
    /// Java's `size`.
    abstract int size();

    /// Java's `isEmpty`.
    bool isEmpty()
    {
        return size() == 0;
    }

    /// Java's `contains`.
    bool contains(T o)
    {
        for (auto it = iterator(); it.hasNext();)
            if (javaEquals(it.next(), o))
                return true;
        return false;
    }

    /// Java's `containsAll`.
    bool containsAll(Collection!T c)
    {
        for (auto it = c.iterator(); it.hasNext();)
            if (!contains(it.next()))
                return false;
        return true;
    }

    /// Java's `add`.
    bool add(T)
    {
        throw new UnsupportedOperationException();
    }

    /// Java's `remove`.
    bool remove(T o)
    {
        for (auto it = iterator(); it.hasNext();)
            if (javaEquals(it.next(), o))
            {
                it.remove();
                return true;
            }
        return false;
    }

    /// Java's `addAll`.
    bool addAll(Collection!T c)
    {
        bool changed;
        foreach (e; c.toArray())
            changed |= add(e);
        return changed;
    }

    /// Java's `removeAll`.
    bool removeAll(Collection!T c)
    {
        return removeIf((T e) => c.contains(e));
    }

    /// Java's `retainAll`.
    bool retainAll(Collection!T c)
    {
        return removeIf((T e) => !c.contains(e));
    }

    /// Java's `removeIf`.
    bool removeIf(bool delegate(T) @safe filter)
    {
        bool changed;
        for (auto it = iterator(); it.hasNext();)
            if (filter(it.next()))
            {
                it.remove();
                changed = true;
            }
        return changed;
    }

    /// Java's `clear`.
    void clear()
    {
        for (auto it = iterator(); it.hasNext();)
        {
            it.next();
            it.remove();
        }
    }

    /// Java's `toArray`.
    T[] toArray()
    {
        T[] result;
        result.reserve(size());
        for (auto it = iterator(); it.hasNext();)
            result ~= it.next();
        return result;
    }

    /// Java's `forEach` defaults.
    mixin Iterable!T.Defaults;

    /// Java's `opApply`.
    int opApply(scope int delegate(T) @safe dg)
    {
        for (auto it = iterator(); it.hasNext();)
            if (const result = dg(it.next()))
                return result;
        return 0;
    }

    /// Java's `toAnyArray`.
    Any[] toAnyArray()
    {
        Any[] result;
        result.reserve(size());
        for (auto it = iterator(); it.hasNext();)
            result ~= Any.of(it.next());
        return result;
    }

    /// Java's `addAny`.
    void addAny(Any element)
    {
        add(element.get!T);
    }

    /// Java's `elementTypeName`.
    string elementTypeName()
    {
        return typeNameOf!T;
    }

    /// Java's `isSet`.
    bool isSet()
    {
        return false;
    }

    /// `[a, b, c]`, each element as `String.valueOf` renders it.
    override string toString()
    {
        string result = "[";
        bool first = true;
        for (auto it = iterator(); it.hasNext();)
        {
            auto e = it.next();
            if (!first)
                result ~= ", ";
            first = false;
            static if (is(T == class) || is(T == interface))
                result ~= (cast(Object) e) is this ? "(this Collection)" : valueOf(e);
            else
                result ~= valueOf(e);
        }
        return result ~ "]";
    }
}

/// Java's `AbstractList`: positional defaults, Java's `equals` and `hashCode`.
