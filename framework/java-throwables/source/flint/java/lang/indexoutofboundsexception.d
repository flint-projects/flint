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
// IndexOutOfBoundsException.java
// Modified by the Flint authors.

/// The Java type `java.lang.IndexOutOfBoundsException`.
module flint.java.lang.indexoutofboundsexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.IndexOutOfBoundsException sha256:4e52b327798a6a3610cac170edac624b8982055d3f3854b6a2ee39d343408a14
/// Thrown to indicate that an index of some sort (such as to an array, to a string, or to a vector) is out of range.
/// Applications can subclass this class to indicate similar exceptions.
class IndexOutOfBoundsException : RuntimeException
{
    /// Constructs an `IndexOutOfBoundsException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.IndexOutOfBoundsException#<init>(): B23
        super(line, file);
    }

    /// Constructs an `IndexOutOfBoundsException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.IndexOutOfBoundsException#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Constructs a new `IndexOutOfBoundsException` class with an argument indicating the illegal index. The index is
    /// included in this exception's detail message. The exact presentation format of the detail message is unspecified.
    this(int index, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.IndexOutOfBoundsException#<init>(int): B2 B3 B19 B23
        super("Index out of range: " ~ javaString(index), file, line);
    }

    /// Constructs a new `IndexOutOfBoundsException` class with an argument indicating the illegal index. The index is
    /// included in this exception's detail message. The exact presentation format of the detail message is unspecified.
    this(long index, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.IndexOutOfBoundsException#<init>(long): B2 B3 B19 B23
        super("Index out of range: " ~ javaString(index), file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.IndexOutOfBoundsException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.IndexOutOfBoundsException"; // Java's getClass().getName()
    }
}
// port:end
