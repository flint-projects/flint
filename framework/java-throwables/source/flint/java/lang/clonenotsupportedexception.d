/*
 * Copyright (c) 1995, 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// CloneNotSupportedException.java
// Modified by the Flint authors.

/// The Java type `java.lang.CloneNotSupportedException`.
module flint.java.lang.clonenotsupportedexception;

import flint.java.internal.compiled.throwables : JavaThrowable;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.CloneNotSupportedException sha256:def271074b4a3855c6195c85ccb15d4b71886e1d2c259d1f50743c9f7549f529
/// Thrown to indicate that the `clone` method in class `Object` has been called to clone an object, but that the
/// object's class does not implement the `Cloneable` interface. Applications that override the `clone` method can also
/// throw this exception to indicate that an object could not or should not be cloned.
class CloneNotSupportedException : JavaThrowable
{
    /// Constructs a `CloneNotSupportedException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.CloneNotSupportedException#<init>(): B23
        super(null, file, line);
    }

    /// Constructs a `CloneNotSupportedException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.CloneNotSupportedException#<init>(String): B3 B23
        super(s, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.CloneNotSupportedException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.CloneNotSupportedException"; // Java's getClass().getName()
    }
}
// port:end
