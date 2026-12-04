/*
 * Copyright (c) 2005, 2019, Oracle and/or its affiliates. All rights reserved.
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
// IOError.java
// Modified by the Flint authors.

/// The Java type `java.io.IOError`.
module flint.java.io.ioerror;

import flint.java.lang.error : Error_;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.IOError sha256:cac834f2cfd6e1dc63edfb2bdc5c2a4fe1311e0cb66853a7f130968420ad44cd
/// Thrown when a serious I/O error has occurred.
class IOError : Error_
{
    /// Constructs a new instance of IOError with the specified cause. The IOError is created with the detail message of
    /// `(cause==null ? null : cause.toString())` (which typically contains the class and detail message of cause).
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.io.IOError#<init>(Throwable): B3 B23
        super(cause, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.IOError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.IOError"; // Java's getClass().getName()
    }
}
// port:end
