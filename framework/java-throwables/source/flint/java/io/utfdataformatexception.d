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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/io/
// UTFDataFormatException.java
// Modified by the Flint authors.

/// The Java type `java.io.UTFDataFormatException`.
module flint.java.io.utfdataformatexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.UTFDataFormatException sha256:037de16e091f344552faee36b1c7ecb9b029e1f650a361156dc90d00550b4a8c
/// Signals that a malformed string in <a href="DataInput.html#modified-utf-8">modified UTF-8</a> format has been read
/// in a data input stream or by any class that implements the data input interface. See the <a
/// href="DataInput.html#modified-utf-8">`DataInput`</a> class description for the format in which modified UTF-8
/// strings are read and written.
class UTFDataFormatException : IOException
{
    /// Constructs a `UTFDataFormatException` with `null` as its error detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.io.UTFDataFormatException#<init>(): B23
        super(line, file);
    }

    /// Constructs a `UTFDataFormatException` with the specified detail message. The string `s` can be retrieved later
    /// by the `java.lang.Throwable.getMessage` method of class `java.lang.Throwable`.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.UTFDataFormatException#<init>(String): B3 B23
        super(s, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.UTFDataFormatException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.UTFDataFormatException"; // Java's getClass().getName()
    }
}
// port:end
