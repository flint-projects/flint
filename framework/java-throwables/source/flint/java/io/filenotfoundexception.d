/*
 * Copyright (c) 1994, 2020, Oracle and/or its affiliates. All rights reserved.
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
// FileNotFoundException.java
// Modified by the Flint authors.

/// The Java type `java.io.FileNotFoundException`.
module flint.java.io.filenotfoundexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.FileNotFoundException sha256:85144584c943c6611e908f28c10f2f427b6dea956646be91cd576cd1d3d4a976
/// Signals that an attempt to open the file denoted by a specified pathname has failed. This exception will be thrown
/// by the `FileInputStream`, `FileOutputStream`, and `RandomAccessFile` constructors when a file with the specified
/// pathname does not exist. It will also be thrown by these constructors if the file does exist but for some reason is
/// inaccessible, for example when an attempt is made to open a read-only file for writing.
class FileNotFoundException : IOException
{
    /// Constructs a `FileNotFoundException` with `null` as its error detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.io.FileNotFoundException#<init>(): B23
        super(line, file);
    }

    /// Constructs a `FileNotFoundException` with the specified detail message. The string `s` can be retrieved later by
    /// the `java.lang.Throwable.getMessage` method of class `java.lang.Throwable`.
    this(string s) pure nothrow @nogc
    {
        // port:translated java.io.FileNotFoundException#<init>(String): B3 B23
        super(s, __FILE__, __LINE__);
    }

    /// Constructs a `FileNotFoundException` with a detail message consisting of the given pathname string followed by
    /// the given reason string. If the `reason` argument is `null` then it will be omitted. This private constructor is
    /// invoked only by native I/O methods.
    private this(string path, string reason, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.io.FileNotFoundException#<init>(String,String): B2 B3 B5 B6 B19 B23 B32
        super(path ~ ((reason is null) ? "" : ((" (" ~ reason) ~ ")")), file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.FileNotFoundException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.FileNotFoundException"; // Java's getClass().getName()
    }
}
// port:end
