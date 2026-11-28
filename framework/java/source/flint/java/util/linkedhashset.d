/*
 * Copyright (c) 2000, 2023, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/LinkedHashSet.java
 * Modified by the Flint authors.
 */
module flint.java.util.linkedhashset;

import flint.java.lang : IllegalStateException, UnsupportedOperationException;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.collection : Collection;
import flint.java.util.iterator : Iterator;
import flint.java.util.set : Set;
import flint.java.util.abstractset : AbstractSet;
import flint.java.util.sequencedcollection : SequencedCollection;
import flint.java.util.sequencedset : SequencedSet;
import flint.java.util.hashset : HashSet;

@safe:

/// Java's `LinkedHashSet`: a set with a well-defined, reversible encounter order.
class LinkedHashSet(T) : HashSet!T, SequencedSet!T
{
    /// An empty set.
    this() pure nothrow @nogc
    {
    }

    /// A set of `c`'s elements.
    this(Collection!T c)
    {
        super(c);
    }

    /// A set of `elements`.
    this(T[] elements)
    {
        super(elements);
    }

    /// Add `e`, or move it, to the front.
    override void addFirst(T e)
    {
        insertFirst(e);
    }

    /// Add `e`, or move it, to the end.
    override void addLast(T e)
    {
        insertLast(e);
    }

    /// The first element. Throws `NoSuchElementException` when empty.
    override T getFirst()
    {
        return firstElement();
    }

    /// The last element. Throws `NoSuchElementException` when empty.
    override T getLast()
    {
        return lastElement();
    }

    /// Remove and return the first element. Throws `NoSuchElementException` when empty.
    override T removeFirst()
    {
        return removeFirstElement();
    }

    /// Remove and return the last element. Throws `NoSuchElementException` when empty.
    override T removeLast()
    {
        return removeLastElement();
    }

    /// A reverse-ordered live view of this set.
    override SequencedSet!T reversed()
    {
        return new ReversedSet!T(this);
    }
}

/++
The reverse-ordered live view `LinkedHashSet.reversed` returns (Java's `ReverseLinkedHashSetView`): every read and
write goes through the base set with the ordering inverted, and `reversed()` is the base set itself.
+/
private final class ReversedSet(T) : AbstractSet!T, SequencedSet!T
{
    private LinkedHashSet!T base;

    this(LinkedHashSet!T base) pure nothrow @nogc
    {
        this.base = base;
    }

    override int size()
    {
        return base.size();
    }

    override bool contains(T o)
    {
        return base.contains(o);
    }

    override Iterator!T iterator()
    {
        return new ReverseSetIterator!T(base);
    }

    override bool add(T e)
    {
        return base.add(e);
    }

    override bool remove(T o)
    {
        return base.remove(o);
    }

    override bool isSet()
    {
        return true;
    }

    override void addFirst(T e)
    {
        base.addLast(e);
    }

    override void addLast(T e)
    {
        base.addFirst(e);
    }

    override T getFirst()
    {
        return base.getLast();
    }

    override T getLast()
    {
        return base.getFirst();
    }

    override T removeFirst()
    {
        return base.removeLast();
    }

    override T removeLast()
    {
        return base.removeFirst();
    }

    override SequencedSet!T reversed()
    {
        return base;
    }
}

/// The base set's elements from the last to the first; `remove` removes the element last returned from the base.
private final class ReverseSetIterator(T) : Iterator!T
{
    private LinkedHashSet!T base;
    private T[] items;
    private int index;
    private bool canRemove;
    private T last;

    this(LinkedHashSet!T base)
    {
        this.base = base;
        this.items = base.toArray();
        this.index = cast(int) items.length - 1;
    }

    bool hasNext() pure nothrow @nogc
    {
        return index >= 0;
    }

    T next()
    {
        if (index < 0)
            throw new NoSuchElementException();
        canRemove = true;
        last = items[index--];
        return last;
    }

    void remove()
    {
        if (!canRemove)
            throw new IllegalStateException();
        base.remove(last);
        canRemove = false;
    }
}
