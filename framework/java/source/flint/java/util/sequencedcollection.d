/*
 * Copyright (c) 2021, 2023, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/SequencedCollection.java
 * Modified by the Flint authors.
 */
module flint.java.util.sequencedcollection;

import flint.java.lang : UnsupportedOperationException;
import flint.java.util.collection : Collection;

@safe:

/++
Java's `SequencedCollection`: a collection with a well-defined encounter order that supports operations at both
ends and is reversible. Mix in `Defaults` for Java's six default methods (rule R3).
+/
interface SequencedCollection(T) : Collection!T
{
    /// A reverse-ordered view of this collection.
    SequencedCollection!T reversed();

    /// Add `e` as the first element.
    void addFirst(T e);
    /// Add `e` as the last element.
    void addLast(T e);
    /// The first element. Throws `NoSuchElementException` when empty.
    T getFirst();
    /// The last element. Throws `NoSuchElementException` when empty.
    T getLast();
    /// Remove and return the first element.
    T removeFirst();
    /// Remove and return the last element.
    T removeLast();

    /// Java's default methods (rule R3).
    mixin template Defaults()
    {
        /// Java's default: `UnsupportedOperationException`.
        void addFirst(T e)
        {
            throw new UnsupportedOperationException();
        }

        /// Java's default: `UnsupportedOperationException`.
        void addLast(T e)
        {
            throw new UnsupportedOperationException();
        }

        /// Java's default: the iterator's first element, which throws `NoSuchElementException` when empty.
        T getFirst()
        {
            return this.iterator().next();
        }

        /// Java's default: the reversed view's first element.
        T getLast()
        {
            return this.reversed().iterator().next();
        }

        /// Java's default: remove through the iterator.
        T removeFirst()
        {
            auto it = this.iterator();
            auto e = it.next();
            it.remove();
            return e;
        }

        /// Java's default: remove through the reversed view's iterator.
        T removeLast()
        {
            auto it = this.reversed().iterator();
            auto e = it.next();
            it.remove();
            return e;
        }
    }
}
