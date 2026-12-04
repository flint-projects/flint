/*
 * Copyright (c) 2009, 2022, Oracle and/or its affiliates. All rights reserved.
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
 * Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/Objects.java
 * Modified by the Flint authors.
 */
module flint.java.util.objects;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.objectmethods : javaEquals, javaHashCode;
import flint.java.lang.string : valueOf;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Objects

/// Java's `Objects`: null-safe helpers.
@CanonicalName("flint.java.util.Objects")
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

    /// Java's `Objects.checkFromIndexSize`: `fromIndex` when the sub-range `[fromIndex, fromIndex + size)` lies
    /// within `[0, length)`, else an `IndexOutOfBoundsException` with Java's detail. A template, so a program that
    /// never calls it links neither the check nor the exception.
    static int checkFromIndexSize()(int fromIndex, int size, int length)
    {
        if ((length | fromIndex | size) < 0 || size > length - fromIndex)
            throwOutOfBoundsFromIndexSize(fromIndex, size, length);
        return fromIndex;
    }
}

// The cold half of `checkFromIndexSize`: jdk.internal.util.Preconditions' message.
private void throwOutOfBoundsFromIndexSize()(int fromIndex, int size, int length)
{
    import flint.engine.aot.text : decimal;
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

    const from = decimal(fromIndex);
    const range = "Range [" ~ from ~ ", " ~ from ~ " + " ~ decimal(size) ~ ")";
    throw new IndexOutOfBoundsException(range ~ " out of bounds for length " ~ decimal(length));
}
