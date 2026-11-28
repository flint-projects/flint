/*
 * Copyright (c) 1997, 2018, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/AbstractSet.java
 * Modified by the Flint authors.
 */
module flint.java.util.abstractset;

import flint.java.lang : javaHashCode;
import flint.java.util.iterator : Iterator;
import flint.java.util.collection : Collection;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;

@safe:

/// Java's `AbstractSet`: everything but the iteration and storage of `AbstractCollection`, plus set `equals`,
/// `hashCode` and `removeAll`.
abstract class AbstractSet(T) : AbstractCollection!T, Set!T
{
    /// Java's `Set.equals`: a set with the same size and elements.
    override bool equals(Object o)
    {
        if (o is this)
            return true;
        auto that = cast(Set!T) o;
        if (that is null || that.size() != size())
            return false;
        return containsAll(that);
    }

    /// Java's `Set.hashCode`: the sum of the elements' hash codes.
    override int hashCode()
    {
        int h;
        for (auto it = iterator(); it.hasNext();)
            h += javaHashCode(it.next());
        return h;
    }

    /// Java's `AbstractSet.removeAll`: iterate the smaller side.
    override bool removeAll(Collection!T c)
    {
        if (size() > c.size())
        {
            bool changed;
            for (auto it = c.iterator(); it.hasNext();)
                changed |= remove(it.next());
            return changed;
        }
        bool changed;
        for (auto it = iterator(); it.hasNext();)
            if (c.contains(it.next()))
            {
                it.remove();
                changed = true;
            }
        return changed;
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
