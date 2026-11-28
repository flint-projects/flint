/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.objects;

import flint.engine.aot.any : Any;
import flint.engine.aot.descriptor : TypeKind;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals, statelessInstance;
import flint.java.lang : ClassCastException, IllegalArgumentException, IllegalStateException, IndexOutOfBoundsException, Iterable, NullPointerException, RuntimeException, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.stream : Stream;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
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
import flint.java.util.arrays : Arrays;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Objects

/// Java's `Objects`: null-safe helpers.
struct Objects
{
    /// Whether `a` and `b` are both null or equal.
    static bool equals(A, B)(A a, B b)
    {
        static if ((is(A == class) || is(A == interface)) && (is(B == class) || is(B == interface)))
            return javaEquals(cast(Object) a, cast(Object) b);
        else
            return a == b;
    }

    /// `hashCode()` of `o`, or 0 for null.
    static int hashCode(T)(T o)
    {
        return javaHashCode(o);
    }

    /// Java's `Objects.hash(values...)`: `31 * h + hashCode(v)` over the values, starting from 1.
    static int hash(Args...)(Args values)
    {
        int h = 1;
        foreach (v; values)
            h = 31 * h + javaHashCode(v);
        return h;
    }

    /// `o`; throws `NullPointerException` with `message` when it is null.
    static T requireNonNull(T)(T o, string message = null)
    {
        if (isNull(o))
            throw new NullPointerException(message);
        return o;
    }

    /// `o`, or `defaultObject` when `o` is null.
    static T requireNonNullElse(T)(T o, T defaultObject)
    {
        return isNull(o) ? requireNonNull(defaultObject, "defaultObj") : o;
    }

    /// Whether `o` is null.
    static bool isNull(T)(T o)
    {
        static if (is(T == class) || is(T == interface) || is(T == E[], E) || is(T : const(char)[]) || is(T == U*, U))
            return o is null;
        else
            return false;
    }

    /// Whether `o` is not null.
    static bool nonNull(T)(T o)
    {
        return !isNull(o);
    }

    /// `String.valueOf(o)`, or `nullDefault` when `o` is null.
    static string toString(T)(T o, string nullDefault = "null")
    {
        return isNull(o) ? nullDefault : valueOf(o);
    }
}

