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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Set.java
 * Modified by the Flint authors.
 */
module flint.java.util.set;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.string : valueOf;
import flint.java.util.collection : Collection;
import flint.java.util.linkedhashset : LinkedHashSet;

@safe:

@CanonicalName("flint.java.util.Set")
interface Set(T) : Collection!T
{
    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the elements.
    static T[] __flintElements()(Set!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable set of `items`.
    static Set!T __flintFromElements()(T[] items)
    {
        return new LinkedHashSet!T(items);
    }

    // O4 (F1): IFTI applies no literal narrowing to T, so a scalar instance keeps a function.
    static if (__traits(isScalar, T))
    {
        /// An unmodifiable set of `elements`. Throws `IllegalArgumentException` on a duplicate, as Java does.
        static Set!T of(T[] elements...)
        {
            auto result = new LinkedHashSet!T();
            foreach (e; elements)
                if (!result.add(e))
                    throw new IllegalArgumentException("duplicate element: " ~ valueOf(e));
            result.freeze();
            return result;
        }
    }
    else
    {
        /// Ditto
        static Set!T of()(T[] elements...)
        {
            auto result = new LinkedHashSet!T();
            foreach (e; elements)
                if (!result.add(e))
                    throw new IllegalArgumentException("duplicate element: " ~ valueOf(e));
            result.freeze();
            return result;
        }
    }

    /// An unmodifiable copy of `c`, without duplicates.
    static Set!T copyOf()(Collection!T c)
    {
        auto result = new LinkedHashSet!T(c);
        result.freeze();
        return result;
    }
}

/// Java's `AbstractCollection`: everything but storage, iteration and `size`.
