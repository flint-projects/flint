/*
 * Copyright (c) 1994, 2022, Oracle and/or its affiliates. All rights reserved.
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
// ClassCastException.java
// Modified by the Flint authors.

/// The Java type `java.lang.ClassCastException`.
module flint.java.lang.classcastexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.ClassCastException sha256:ae06d54f35350c343a94c54dd7277643561ae38eedb129ba975646c110eabdb7
/// Thrown to indicate that the code has attempted to cast an object to a subclass of which it is not an instance. For
/// example, the following code generates a `ClassCastException`: <blockquote> Object x = Integer.valueOf(0);
/// System.out.println((String)x); </blockquote>
class ClassCastException : RuntimeException
{
    /// Constructs a `ClassCastException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.ClassCastException#<init>(): B23
        super(line, file);
    }

    /// Constructs a `ClassCastException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.ClassCastException#<init>(String): B3 B23
        super(s, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.ClassCastException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.ClassCastException"; // Java's getClass().getName()
    }
}
// port:end
