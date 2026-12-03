/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/AbstractCollection.java
 * Modified by the Flint authors.
 */
module flint.java.util.abstractcollection;

import flint.engine.aot.name : CanonicalName;
import flint.engine.aot.any : Any;
import flint.engine.aot.name : typeNameOf;
import flint.java.lang.iterable : Iterable;
import flint.java.lang.objectmethods : javaEquals;
import flint.java.lang.string : valueOf;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.iterator : Iterator;
import flint.java.util.collection : Collection;

@safe:

@CanonicalName("flint.java.util.AbstractCollection")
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
