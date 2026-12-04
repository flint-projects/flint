/*
 * Copyright (c) 1994, 2019, Oracle and/or its affiliates. All rights reserved.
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
// ArrayIndexOutOfBoundsException.java
// Modified by the Flint authors.

/// The Java type `java.lang.ArrayIndexOutOfBoundsException`.
module flint.java.lang.arrayindexoutofboundsexception;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.ArrayIndexOutOfBoundsException sha256:127ddf5ab0aef23a51bc66347569f401fdcd3fbdde9a69e92ed6fc0838d14fa4
/// Thrown to indicate that an array has been accessed with an illegal index. The index is either negative or greater
/// than or equal to the size of the array.
class ArrayIndexOutOfBoundsException : IndexOutOfBoundsException
{
    /// Constructs an `ArrayIndexOutOfBoundsException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.ArrayIndexOutOfBoundsException#<init>(): B23
        super(line, file);
    }

    /// Constructs an `ArrayIndexOutOfBoundsException` class with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.ArrayIndexOutOfBoundsException#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Constructs a new `ArrayIndexOutOfBoundsException` class with an argument indicating the illegal index. The index
    /// is included in this exception's detail message. The exact presentation format of the detail message is
    /// unspecified.
    this(int index, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.ArrayIndexOutOfBoundsException#<init>(int): B2 B3 B19 B23
        super("Array index out of range: " ~ javaString(index), file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.ArrayIndexOutOfBoundsException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.ArrayIndexOutOfBoundsException"; // Java's getClass().getName()
    }
}
// port:end
