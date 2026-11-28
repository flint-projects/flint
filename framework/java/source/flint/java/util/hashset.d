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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/HashSet.java
 * Modified by the Flint authors.
 */
module flint.java.util.hashset;

import flint.engine.aot.any : Any;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses;
import flint.java.lang : IllegalStateException, UnsupportedOperationException, javaHashCode, throwIterableNullAction, valueOf;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.iterator : Iterator;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.arraylist : isErasedElement;
import flint.java.util.function_.consumer : Consumer;

@safe:

class HashSet(T) if (!isErasedElement!T) : AbstractCollection!T, Set!T
{
    /// Descriptor hook: storage is private, not JSON properties.
    enum __flintOpaque = true;

    private T[] items;
    private size_t[T] positions;
    private bool frozen;

    /// An empty set.
    this() pure nothrow @nogc
    {
    }

    /// A set of `c`'s elements.
    this(Collection!T c)
    {
        foreach (e; c.toArray())
            insert(e);
    }

    /// A set of `elements` (the D array conversion of R10).
    this(T[] elements)
    {
        foreach (e; elements)
            insert(e);
    }

    private bool insert(T e)
    {
        if (e in positions)
            return false;
        positions[e] = items.length;
        items ~= e;
        return true;
    }

    package(flint.java) void freeze() pure nothrow @nogc
    {
        frozen = true;
    }

    private void checkModifiable()
    {
        if (frozen)
            throw new UnsupportedOperationException();
    }

    override int size()
    {
        return cast(int) items.length;
    }

    override bool contains(T o)
    {
        return (o in positions) !is null;
    }

    override bool add(T e)
    {
        checkModifiable();
        return insert(e);
    }

    override bool remove(T o)
    {
        checkModifiable();
        auto position = o in positions;
        if (position is null)
            return false;
        removeAtPosition(*position);
        return true;
    }

    private void removeAtPosition(size_t position)
    {
        positions.remove(items[position]);
        foreach (i; position + 1 .. items.length)
        {
            items[i - 1] = items[i];
            positions[items[i - 1]] = i - 1;
        }
        items = items[0 .. $ - 1];
    }

    override bool removeIf(bool delegate(T) @safe filter)
    {
        checkModifiable();
        T[] kept;
        foreach (e; items)
            if (!filter(e))
                kept ~= e;
        if (kept.length == items.length)
            return false;
        items = null;
        positions = null;
        foreach (e; kept)
            add(e);
        return true;
    }

    override void clear()
    {
        checkModifiable();
        items = null;
        positions = null;
    }

    override T[] toArray()
    {
        return items.dup;
    }

    override Iterator!T iterator()
    {
        return new SetIterator(this);
    }

    override bool isSet()
    {
        return true;
    }

    /// The first element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T firstElement()
    {
        if (items.length == 0)
            throw new NoSuchElementException();
        return items[0];
    }

    /// The last element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T lastElement()
    {
        if (items.length == 0)
            throw new NoSuchElementException();
        return items[$ - 1];
    }

    /// Add `e`, or move it, to the first position.
    package(flint.java.util) void insertFirst(T e)
    {
        checkModifiable();
        if (auto position = e in positions)
            removeAtPosition(*position);
        items = e ~ items;
        foreach (i; 0 .. items.length)
            positions[items[i]] = i;
    }

    /// Add `e`, or move it, to the last position.
    package(flint.java.util) void insertLast(T e)
    {
        checkModifiable();
        if (auto position = e in positions)
            removeAtPosition(*position);
        insert(e);
    }

    /// Remove and return the first element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T removeFirstElement()
    {
        checkModifiable();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = items[0];
        removeAtPosition(0);
        return e;
    }

    /// Remove and return the last element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T removeLastElement()
    {
        checkModifiable();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = items[$ - 1];
        removeAtPosition(items.length - 1);
        return e;
    }

    private static final class SetIterator : Iterator!T
    {
        private HashSet!T set;
        private size_t cursor;
        private bool canRemove;

        this(HashSet!T set) pure nothrow @nogc
        {
            this.set = set;
        }

        bool hasNext()
        {
            return cursor < set.items.length;
        }

        T next()
        {
            if (cursor >= set.items.length)
                throw new NoSuchElementException();
            canRemove = true;
            return set.items[cursor++];
        }

        void remove()
        {
            if (!canRemove)
                throw new IllegalStateException();
            set.checkModifiable();
            set.removeAtPosition(--cursor);
            canRemove = false;
        }
    }

    /// Java's `Set.equals`: another set with the same elements.
    bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(Set!T) o;
        return that !is null && that.size() == size() && containsAll(that);
    }

    /// Java's `Set.hashCode`: the sum of the elements' hash codes.
    int hashCode()
    {
        int h;
        foreach (e; items)
            h += javaHashCode(e);
        return h;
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

/++
The non-template part of an erased set of a class: elements as `Object`s in insertion order, positions keyed by the
elements themselves (an associative array keyed by `Object` hashes and compares through the same virtual `toHash`
and `opEquals` as one keyed by the class), and the frozen flag of `Set.of` and `emptySet`.
+/
abstract class ErasedHashSet : RawCollection
{
    // Only the typed HashSet facade in this module stores here, each storing only its own T: the erasure invariant.
    private Object[] items;
    private size_t[Object] positions;
    private bool frozen;

    /// Java's `Set.equals`, typed by the facade.
    abstract bool equals(Object o);
    /// Java's `Set.hashCode`, typed by the facade (an element's `hashCode` may be its class's own).
    abstract int hashCode();

    private bool insertObject(Object e)
    {
        if (e in positions)
            return false;
        positions[e] = items.length;
        items ~= e;
        return true;
    }

    package(flint.java) void freeze() pure nothrow @nogc
    {
        frozen = true;
    }

    private void checkModifiable()
    {
        if (frozen)
            throw new UnsupportedOperationException();
    }

    /// How many elements.
    int size()
    {
        return cast(int) items.length;
    }

    /// Java's `isEmpty`.
    bool isEmpty()
    {
        return items.length == 0;
    }

    /// A set is a set.
    bool isSet()
    {
        return true;
    }

    /// Java's `clear`. Throws `UnsupportedOperationException` when frozen.
    void clear()
    {
        checkModifiable();
        items = null;
        positions = null;
    }

    private bool containsObject(Object o)
    {
        return (o in positions) !is null;
    }

    private bool removeObject(Object o)
    {
        checkModifiable();
        auto position = o in positions;
        if (position is null)
            return false;
        removeAtPosition(*position);
        return true;
    }

    private void removeAtPosition(size_t position)
    {
        positions.remove(items[position]);
        foreach (i; position + 1 .. items.length)
        {
            items[i - 1] = items[i];
            positions[items[i - 1]] = i - 1;
        }
        items = items[0 .. $ - 1];
    }

    /// The first element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) Object firstObject()
    {
        if (items.length == 0)
            throw new NoSuchElementException();
        return items[0];
    }

    /// The last element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) Object lastObject()
    {
        if (items.length == 0)
            throw new NoSuchElementException();
        return items[$ - 1];
    }

    /// Add `e`, or move it, to the first position.
    package(flint.java.util) void insertObjectFirst(Object e)
    {
        checkModifiable();
        if (auto position = e in positions)
            removeAtPosition(*position);
        items = e ~ items;
        foreach (i; 0 .. items.length)
            positions[items[i]] = i;
    }

    /// Add `e`, or move it, to the last position.
    package(flint.java.util) void insertObjectLast(Object e)
    {
        checkModifiable();
        if (auto position = e in positions)
            removeAtPosition(*position);
        insertObject(e);
    }

    /// Remove and return the first element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) Object removeFirstObject()
    {
        checkModifiable();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = items[0];
        removeAtPosition(0);
        return e;
    }

    /// Remove and return the last element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) Object removeLastObject()
    {
        checkModifiable();
        if (items.length == 0)
            throw new NoSuchElementException();
        auto e = items[$ - 1];
        removeAtPosition(items.length - 1);
        return e;
    }

    private bool removeObjectsIf(scope bool delegate(Object) @safe filter)
    {
        checkModifiable();
        Object[] kept;
        foreach (e; items)
            if (!filter(e))
                kept ~= e;
        if (kept.length == items.length)
            return false;
        items = null;
        positions = null;
        foreach (e; kept)
            insertObject(e);
        return true;
    }

    /// Every element boxed as an `Any` of the element type named `typeName`.
    final Any[] objectsToAny(string typeName)
    {
        auto result = new Any[items.length];
        foreach (i, ref e; result)
            e = Any.ofObject(items[i], typeName);
        return result;
    }

    /// `[a, b, c]`, each element as `String.valueOf` renders it.
    override string toString()
    {
        string result = "[";
        foreach (i, e; items)
        {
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

/// Java's `HashSet` of a class: the erased storage and thin typed methods. Iterates in insertion order.
class HashSet(T) if (isErasedElement!T) : ErasedHashSet, Set!T
{
    /// Descriptor hook: storage is private, not JSON properties.
    enum __flintOpaque = true;

    /// An empty set.
    this() pure nothrow @nogc
    {
    }

    /// A set of `c`'s elements.
    this(Collection!T c)
    {
        foreach (e; c.toArray())
            insertObject(e);
    }

    /// A set of `elements` (the D array conversion of R10).
    this(T[] elements)
    {
        foreach (e; elements)
            insertObject(e);
    }

    bool contains(T o)
    {
        return containsObject(o);
    }

    bool containsAll(Collection!T c)
    {
        for (auto it = c.iterator(); it.hasNext();)
            if (!contains(it.next()))
                return false;
        return true;
    }

    bool add(T e)
    {
        checkModifiable();
        return insertObject(e);
    }

    bool remove(T o)
    {
        return removeObject(o);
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

    bool removeIf(bool delegate(T) @safe filter)
    {
        return removeObjectsIf((Object e) => filter(assumeClass!T(e)));
    }

    T[] toArray()
    {
        return assumeClasses!T(items).dup;
    }

    Iterator!T iterator()
    {
        return new ErasedSetIterator!T(this);
    }

    void forEach(void delegate(T) @safe action)
    {
        if (action is null)
            throwIterableNullAction();
        for (size_t i = 0; i < items.length; i++)
            action(assumeClass!T(items[i]));
    }

    void forEach(Consumer!T action)
    {
        if (action is null)
            throwIterableNullAction();
        for (size_t i = 0; i < items.length; i++)
            action.accept(assumeClass!T(items[i]));
    }

    int opApply(scope int delegate(T) @safe dg)
    {
        for (size_t i = 0; i < items.length; i++)
            if (const result = dg(assumeClass!T(items[i])))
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

    /// The first element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T firstElement()
    {
        return assumeClass!T(firstObject());
    }

    /// The last element in insertion order. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T lastElement()
    {
        return assumeClass!T(lastObject());
    }

    /// Add `e`, or move it, to the first position.
    package(flint.java.util) void insertFirst(T e)
    {
        insertObjectFirst(cast(Object) e);
    }

    /// Add `e`, or move it, to the last position.
    package(flint.java.util) void insertLast(T e)
    {
        insertObjectLast(cast(Object) e);
    }

    /// Remove and return the first element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T removeFirstElement()
    {
        return assumeClass!T(removeFirstObject());
    }

    /// Remove and return the last element. Throws `NoSuchElementException` when empty.
    package(flint.java.util) T removeLastElement()
    {
        return assumeClass!T(removeLastObject());
    }

    /// Java's `Set.equals`: another set with the same elements.
    override bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(Set!T) o;
        return that !is null && that.size() == size() && containsAll(that);
    }

    /// Java's `Set.hashCode`: the sum of the elements' hash codes.
    override int hashCode()
    {
        int h;
        foreach (e; items)
            h += javaHashCode(assumeClass!T(e));
        return h;
    }
}

/// The iterator of an erased set: insertion order; `remove` honours the frozen flag.
private final class ErasedSetIterator(T) : Iterator!T
{
    private ErasedHashSet set;
    private size_t cursor;
    private bool canRemove;

    this(ErasedHashSet set) pure nothrow @nogc
    {
        this.set = set;
    }

    bool hasNext()
    {
        return cursor < set.items.length;
    }

    T next()
    {
        if (cursor >= set.items.length)
            throw new NoSuchElementException();
        canRemove = true;
        return assumeClass!T(set.items[cursor++]);
    }

    void remove()
    {
        if (!canRemove)
            throw new IllegalStateException();
        set.checkModifiable();
        set.removeAtPosition(--cursor);
        canRemove = false;
    }
}

/// Java's `LinkedHashSet`: a `HashSet` that iterates in insertion order.
