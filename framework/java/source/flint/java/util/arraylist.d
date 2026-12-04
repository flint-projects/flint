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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/ArrayList.java
 * Modified by the Flint authors.
 */
module flint.java.util.arraylist;

import flint.engine.aot.name : CanonicalName;
import flint.engine.aot.any : Any;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals;
import flint.java.lang.classcastexception : ClassCastException;
import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.objectmethods : javaHashCode;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.string : valueOf;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.lang.iterable : throwIterableNullAction;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.collection : Collection;
import flint.java.util.list : List;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.function_.consumer : Consumer;

@safe:

package(flint.java.util) final class EmptyList(T) if (!isErasedListElement!T) : AbstractList!T
{
    override T get(int index)
    {
        checkIndex(index, 0);
        assert(false, "checkIndex throws for an empty list");
    }

    override int size()
    {
        return 0;
    }

    override T[] toArray()
    {
        return null;
    }

    override bool remove(T o)
    {
        throw new UnsupportedOperationException();
    }

    override void clear()
    {
        throw new UnsupportedOperationException();
    }

    override bool removeIf(bool delegate(T) @safe filter)
    {
        throw new UnsupportedOperationException();
    }

    override void sort(Comparator!T c)
    {
        throw new UnsupportedOperationException();
    }
}

package(flint.java.util) final class ImmutableList(T) if (!isErasedListElement!T) : AbstractList!T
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

    override int size()
    {
        return cast(int) items.length;
    }

    override T[] toArray()
    {
        return items.dup;
    }

    override bool remove(T o)
    {
        throw new UnsupportedOperationException();
    }

    override void clear()
    {
        throw new UnsupportedOperationException();
    }

    override bool removeIf(bool delegate(T) @safe filter)
    {
        throw new UnsupportedOperationException();
    }

    override void sort(Comparator!T c)
    {
        throw new UnsupportedOperationException();
    }
}

package(flint.java.util) void checkIndex(int index, int length)
{
    if (index < 0 || index >= length)
        throwListIndex(index, length);
}

pragma(inline, false) private void throwListIndex(int index, int length)
{
    throw new IndexOutOfBoundsException("Index " ~ valueOf(index) ~ " out of bounds for length " ~ valueOf(length));
}

/// Java's `ArrayList`: a resizable array.
@CanonicalName("flint.java.util.ArrayList")
class ArrayList(T) if (!isErasedListElement!T) : AbstractList!T
{
    /// Descriptor hook: storage is private, not JSON properties.
    enum __flintOpaque = true;

    private T[] items;

    /// An empty list.
    this() pure nothrow @nogc
    {
    }

    /// An empty list with room for `initialCapacity` elements.
    this(int initialCapacity)
    {
        if (initialCapacity < 0)
            throw new IllegalArgumentException("Illegal Capacity: " ~ valueOf(initialCapacity));
        items.reserve(initialCapacity);
    }

    /// A list of `c`'s elements, in its iteration order.
    this(Collection!T c)
    {
        items = c.toArray();
    }

    /// A list of a copy of `elements` (the D array conversion of R10).
    this(T[] elements) pure nothrow
    {
        items = elements.dup;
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

    override void add(int index, T element)
    {
        if (index < 0 || index > items.length)
            throw new IndexOutOfBoundsException("Index: " ~ valueOf(index) ~ ", Size: " ~ valueOf(cast(int) items
                    .length));
        items ~= element;
        foreach_reverse (i; index + 1 .. items.length)
            items[i] = items[i - 1];
        items[index] = element;
    }

    override bool add(T e)
    {
        items ~= e;
        return true;
    }

    override T removeAt(int index)
    {
        checkIndex(index, cast(int) items.length);
        auto removed = items[index];
        foreach (i; index + 1 .. items.length)
            items[i - 1] = items[i];
        items = items[0 .. $ - 1];
        return removed;
    }

    alias remove = AbstractList!T.remove;

    override bool removeIf(bool delegate(T) @safe filter)
    {
        size_t kept;
        foreach (e; items)
            if (!filter(e))
                items[kept++] = e;
        const changed = kept != items.length;
        items = items[0 .. kept];
        return changed;
    }

    override int size()
    {
        return cast(int) items.length;
    }

    override void clear()
    {
        items = null;
    }

    override T[] toArray()
    {
        return items.dup;
    }

    override void sort(Comparator!T c)
    {
        if (c is null)
            stableSort(items, (T a, T b) => compareNatural(a, b));
        else
            stableSort(items, &c.compare);
    }

    /// Ensure room for `minCapacity` elements.
    void ensureCapacity(int minCapacity)
    {
        if (minCapacity > 0)
            items.reserve(minCapacity);
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Erased lists (playbook B-1): one Object store for D class and interface elements.

/// Whether T uses the class-only storage reinterpretation shared by lists and sets.
enum bool isErasedElement(T) = is(T == class);

package(flint.java.util) template isListInterface(T)
{
    static if (is(T == interface))
        enum isListInterface = __traits(getLinkage, T) == "D";
    else
        enum isListInterface = false;
}

package(flint.java.util) enum bool isErasedListElement(T) = isErasedElement!T || isListInterface!T;

pragma(inline, false) private void throwListInsertionIndex(int index, int length)
{
    throw new IndexOutOfBoundsException("Index: " ~ valueOf(index) ~ ", Size: " ~ valueOf(length));
}

pragma(inline, false) private void invalidListInterface()
{
    throw new ClassCastException("Erased list element does not implement the list's element interface");
}

private T listInterfaceElement(T)(Object element)
{
    auto reference = cast(T) element;
    if (reference is null && element !is null)
        invalidListInterface();
    return reference;
}

private template listElement(T)
{
    static if (isListInterface!T)
        alias listElement = listInterfaceElement!T;
    else
        alias listElement = assumeClass!T;
}

private Object[] copyInterfaceObjects(T)(scope T[] source) pure nothrow
{
    auto copy = new Object[source.length];
    foreach (index, value; source)
        copy[index] = cast(Object) value;
    return copy;
}

private T[] copyInterfaceArray(T)(Object[] source)
{
    auto copy = new T[source.length];
    foreach (index, value; source)
        copy[index] = listInterfaceElement!T(value);
    return copy;
}

/++
The non-template part of an erased list: everything that needs only `Object` (search, `toString`, boxing,
bounds), over `objectAt` and `size`. No fields, so a stateless list (`EmptyList`) can share one instance.
+/
@CanonicalName("flint.java.util.ErasedList")
abstract class ErasedList : RawCollection
{
    /// The element at `index`. Throws `IndexOutOfBoundsException`.
    abstract Object objectAt(int index);
    /// How many elements.
    abstract int size();
    /// Java's `List.equals`, typed by the facade.
    abstract bool equals(Object o);
    /// Java's `List.hashCode`, typed by the facade (an element's `hashCode` may be its class's own).
    abstract int hashCode();

    /// Java's `isEmpty`.
    bool isEmpty()
    {
        return size() == 0;
    }

    /// A list is not a set.
    bool isSet()
    {
        return false;
    }

    /// The first index of an element equal to `o`, or -1.
    final int indexOfObject(Object o)
    {
        foreach (i; 0 .. size())
            if (objectEquals(objectAt(i), o))
                return i;
        return -1;
    }

    /// The last index of an element equal to `o`, or -1.
    final int lastIndexOfObject(Object o)
    {
        for (int i = size() - 1; i >= 0; i--)
            if (objectEquals(objectAt(i), o))
                return i;
        return -1;
    }

    /// The elements from `fromIndex` to `toIndex` as new storage. Throws `IndexOutOfBoundsException`.
    final Object[] objectsBetween(int fromIndex, int toIndex)
    {
        if (fromIndex < 0 || toIndex > size() || fromIndex > toIndex)
            throw new IndexOutOfBoundsException("fromIndex: " ~ valueOf(
                    fromIndex) ~ ", toIndex: " ~ valueOf(toIndex) ~ ", size: " ~ valueOf(size()));
        auto result = new Object[toIndex - fromIndex];
        foreach (i, ref e; result)
            e = objectAt(fromIndex + cast(int) i);
        return result;
    }

    /// Every element boxed as an `Any` of the element type named `typeName`.
    final Any[] objectsToAny(string typeName)
    {
        auto result = new Any[size()];
        foreach (i, ref e; result)
            e = Any.ofObject(objectAt(cast(int) i), typeName);
        return result;
    }

    /// Whether `o` is a list of the same size whose elements equal these in order (`that` reads its elements).
    final bool equalsElements(int thatSize, scope Object delegate(int) @safe that)
    {
        if (thatSize != size())
            return false;
        foreach (i; 0 .. thatSize)
            if (!objectEquals(objectAt(i), that(i)))
                return false;
        return true;
    }

    /// `[a, b, c]`, each element as `String.valueOf` renders it.
    override string toString()
    {
        string result = "[";
        foreach (i; 0 .. size())
        {
            auto e = objectAt(i);
            if (i)
                result ~= ", ";
            result ~= e is this ? "(this Collection)" : valueOf(e);
        }
        return result ~ "]";
    }

    override bool opEquals(Object o)
    {
        return equals(o);
    }

    override size_t toHash() @safe nothrow
    {
        try
            return cast(uint) hashCode();
        catch (Exception)
            return 0;
    }
}

/// Shared storage and mutations for erased lists. Every stored Object is null or a typed list element.
@CanonicalName("flint.java.util.ErasedArrayList")
abstract class ErasedArrayList : ErasedList
{
    // Only typed facades in this module store here, each storing only its own T: the erasure invariant.
    private Object[] items;

    override Object objectAt(int index)
    {
        checkIndex(index, cast(int) items.length);
        return items[index];
    }

    override int size()
    {
        return cast(int) items.length;
    }

    private void insertObject(int index, Object element)
    {
        if (index < 0 || index > items.length)
            throwListInsertionIndex(index, cast(int) items.length);
        items ~= element;
        foreach_reverse (i; index + 1 .. items.length)
            items[i] = items[i - 1];
        items[index] = element;
    }

    private Object removeObjectAt(int index)
    {
        checkIndex(index, cast(int) items.length);
        auto removed = items[index];
        foreach (i; index + 1 .. items.length)
            items[i - 1] = items[i];
        items = items[0 .. $ - 1];
        return removed;
    }

    private bool removeObjectsIf(scope bool delegate(Object) @safe filter)
    {
        size_t kept;
        foreach (e; items)
            if (!filter(e))
                items[kept++] = e;
        const changed = kept != items.length;
        items = items[0 .. kept];
        return changed;
    }

    private void sortObjects(scope int delegate(Object, Object) @safe compare)
    {
        stableSort(items, compare);
    }
}

/++
The typed methods of an erased list of `T` over `ErasedList`: each reads or writes through the `Object`
operations and views elements as `T`. `mutable` lists (`ArrayList`) write their `ErasedArrayList` storage; the
others throw `UnsupportedOperationException` from every mutator, as Java's unmodifiable lists do.
+/
private mixin template ErasedListMethods(T, bool mutable)
{
    T get(int index)
    {
        return listElement!T(objectAt(index));
    }

    static if (mutable)
    {
        T set(int index, T element)
        {
            checkIndex(index, cast(int) items.length);
            auto previous = items[index];
            items[index] = cast(Object) element;
            return listElement!T(previous);
        }

        void add(int index, T element)
        {
            insertObject(index, cast(Object) element);
        }

        bool add(T e)
        {
            items ~= cast(Object) e;
            return true;
        }

        T removeAt(int index)
        {
            return listElement!T(removeObjectAt(index));
        }

        bool remove(T o)
        {
            const index = indexOfObject(cast(Object) o);
            if (index < 0)
                return false;
            removeAt(index);
            return true;
        }

        bool removeIf(bool delegate(T) @safe filter)
        {
            return removeObjectsIf((Object e) => filter(listElement!T(e)));
        }

        void clear()
        {
            items = null;
        }

        T[] toArray()
        {
            static if (isListInterface!T)
                return copyInterfaceArray!T(items);
            else
                return assumeClasses!T(items).dup;
        }

        void sort(Comparator!T c)
        {
            if (c is null)
                sortObjects((Object a, Object b) => compareNatural(listElement!T(a), listElement!T(b)));
            else
                sortObjects((Object a, Object b) => c.compare(listElement!T(a), listElement!T(b)));
        }
    }
    else
    {
        T set(int, T)
        {
            throw new UnsupportedOperationException();
        }

        void add(int, T)
        {
            throw new UnsupportedOperationException();
        }

        bool add(T e)
        {
            add(size(), e);
            return true;
        }

        T removeAt(int)
        {
            throw new UnsupportedOperationException();
        }

        bool remove(T o)
        {
            throw new UnsupportedOperationException();
        }

        bool removeIf(bool delegate(T) @safe filter)
        {
            throw new UnsupportedOperationException();
        }

        void clear()
        {
            throw new UnsupportedOperationException();
        }

        T[] toArray()
        {
            auto result = new T[size()];
            foreach (i, ref e; result)
                e = get(cast(int) i);
            return result;
        }

        void sort(Comparator!T c)
        {
            throw new UnsupportedOperationException();
        }
    }

    int indexOf(T o)
    {
        return indexOfObject(cast(Object) o);
    }

    int lastIndexOf(T o)
    {
        return lastIndexOfObject(cast(Object) o);
    }

    bool contains(T o)
    {
        return indexOfObject(cast(Object) o) >= 0;
    }

    bool containsAll(Collection!T c)
    {
        for (auto it = c.iterator(); it.hasNext();)
            if (!contains(it.next()))
                return false;
        return true;
    }

    bool addAll(Collection!T c)
    {
        bool changed;
        foreach (e; c.toArray())
            changed |= add(e);
        return changed;
    }

    bool removeAll(Collection!T c)
    {
        return removeIf((T e) => c.contains(e));
    }

    bool retainAll(Collection!T c)
    {
        return removeIf((T e) => !c.contains(e));
    }

    List!T subList(int fromIndex, int toIndex)
    {
        auto result = new ArrayList!T();
        result.items = objectsBetween(fromIndex, toIndex);
        return result;
    }

    T getFirst()
    {
        if (size() == 0)
            throw new NoSuchElementException();
        return get(0);
    }

    T getLast()
    {
        if (size() == 0)
            throw new NoSuchElementException();
        return get(size() - 1);
    }

    Iterator!T iterator()
    {
        return new ErasedListIterator!T(this);
    }

    void forEach(void delegate(T) @safe action)
    {
        if (action is null)
            throwIterableNullAction();
        for (int i = 0; i < size(); i++)
            action(get(i));
    }

    void forEach(Consumer!T action)
    {
        if (action is null)
            throwIterableNullAction();
        for (int i = 0; i < size(); i++)
            action.accept(get(i));
    }

    int opApply(scope int delegate(T) @safe dg)
    {
        for (int i = 0; i < size(); i++)
            if (const result = dg(get(i)))
                return result;
        return 0;
    }

    Any[] toAnyArray()
    {
        return objectsToAny(typeNameOf!T);
    }

    void addAny(Any element)
    {
        add(element.get!T);
    }

    string elementTypeName()
    {
        return typeNameOf!T;
    }

    override bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(List!T) o;
        return that !is null && equalsElements(that.size(), (int i) => cast(Object) that.get(i));
    }

    override int hashCode()
    {
        int h = 1;
        foreach (i; 0 .. size())
            h = 31 * h + javaHashCode(get(i));
        return h;
    }
}

/// The iterator of an erased list: `AbstractList`'s, reading through the list's `get` and removing with `removeAt`.
private final class ErasedListIterator(T) : Iterator!T
{
    private List!T list;
    private int cursor;
    private int last = -1;

    this(List!T list) pure nothrow @nogc
    {
        this.list = list;
    }

    bool hasNext()
    {
        return cursor < list.size();
    }

    T next()
    {
        if (cursor >= list.size())
            throw new NoSuchElementException();
        last = cursor;
        return list.get(cursor++);
    }

    void remove()
    {
        if (last < 0)
            throw new IllegalStateException();
        list.removeAt(last);
        cursor = last;
        last = -1;
    }
}

package(flint.java.util) final class UnmodifiableListIterator(T) : Iterator!T
{
    private Iterator!T backing;

    this(Iterator!T backing) pure nothrow @nogc
    {
        this.backing = backing;
    }

    bool hasNext()
    {
        return backing.hasNext();
    }

    T next()
    {
        return backing.next();
    }

    void remove()
    {
        throw new UnsupportedOperationException();
    }
}

/// Java's `ArrayList` over the shared reference storage.
@CanonicalName("flint.java.util.ArrayList")
class ArrayList(T) if (isErasedListElement!T) : ErasedArrayList, List!T
{
    /// Descriptor hook: storage is private, not JSON properties.
    enum __flintOpaque = true;

    mixin ErasedListMethods!(T, true) erased;
    // Java's remove(T) from the methods and List's remove(int index) in one overload set.
    alias remove = erased.remove;
    alias remove = List!T.remove;

    /// An empty list.
    this() pure nothrow @nogc
    {
    }

    /// An empty list with room for `initialCapacity` elements.
    this(int initialCapacity)
    {
        if (initialCapacity < 0)
            throw new IllegalArgumentException("Illegal Capacity: " ~ valueOf(initialCapacity));
        items.reserve(initialCapacity);
    }

    /// A list of `c`'s elements, in its iteration order.
    this(Collection!T c)
    {
        static if (isListInterface!T)
            items = copyInterfaceObjects(c.toArray());
        else
            items = asObjects(c.toArray());
    }

    /// A list of a copy of `elements` (the D array conversion of R10).
    this(T[] elements) pure nothrow
    {
        static if (isListInterface!T)
            items = copyInterfaceObjects(elements);
        else
            items = asObjects(elements.dup);
    }

    override T get(int index)
    {
        checkIndex(index, cast(int) items.length);
        return listElement!T(items[index]);
    }

    static if (isListInterface!T)
    {
        override Object objectAt(int index)
        {
            return cast(Object) get(index);
        }
    }

    /// Ensure room for `minCapacity` elements.
    void ensureCapacity(int minCapacity)
    {
        if (minCapacity > 0)
            items.reserve(minCapacity);
    }
}

/// An unmodifiable erased list over its own array (`List.of`, `copyOf`, `singletonList`).
package(flint.java.util) final class ImmutableList(T) if (isErasedListElement!T) : ErasedArrayList, List!T
{
    mixin ErasedListMethods!(T, false) erased;
    // Java's remove(T) from the methods and List's remove(int index) in one overload set.
    alias remove = erased.remove;
    alias remove = List!T.remove;

    static if (isListInterface!T)
    {
        this(scope T[] items) pure nothrow
        {
            this.items = copyInterfaceObjects(items);
        }
    }
    else
    {
        this(T[] items) pure nothrow @nogc
        {
            this.items = asObjects(items);
        }
    }

    override T[] toArray()
    {
        static if (isListInterface!T)
            return copyInterfaceArray!T(items);
        else
            return assumeClasses!T(items).dup;
    }
}

/// Java's erased `Collections.EMPTY_LIST`: no fields, so one instance serves every caller.
package(flint.java.util) final class EmptyList(T) if (isErasedListElement!T) : ErasedList, List!T
{
    mixin ErasedListMethods!(T, false) erased;
    // Java's remove(T) from the methods and List's remove(int index) in one overload set.
    alias remove = erased.remove;
    alias remove = List!T.remove;

    override Object objectAt(int index)
    {
        checkIndex(index, 0);
        assert(false, "checkIndex throws for an empty list");
    }

    override int size()
    {
        return 0;
    }

    override T[] toArray()
    {
        return null;
    }
}

/// An erased `Collections.unmodifiableList`: reads through to `backing`, every mutator throws.
package(flint.java.util) final class ErasedUnmodifiableList(T) if (isErasedListElement!T) : ErasedList, List!T
{
    mixin ErasedListMethods!(T, false) erased;
    // Java's remove(T) from the methods and List's remove(int index) in one overload set.
    alias remove = erased.remove;
    alias remove = List!T.remove;

    private List!T backing;

    this(List!T backing) pure nothrow @nogc
    {
        this.backing = backing;
    }

    override Object objectAt(int index)
    {
        return cast(Object) backing.get(index);
    }

    override T get(int index)
    {
        return backing.get(index);
    }

    override int size()
    {
        return backing.size();
    }

    override Iterator!T iterator()
    {
        return new UnmodifiableListIterator!T(backing.iterator());
    }
}

/// Java's `HashSet`. Iterates in insertion order (a rulebook deviation; Java's order is unspecified).
