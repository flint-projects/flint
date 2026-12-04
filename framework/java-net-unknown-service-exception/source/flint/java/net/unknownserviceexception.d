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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/net/
// UnknownServiceException.java
// Modified by the Flint authors.

/// The Java type `java.net.UnknownServiceException`.
module flint.java.net.unknownserviceexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.net.UnknownServiceException sha256:696e8c930df196592869ddf07313004dab2507d2bb0848e1a53907b7a6028a89
/// Thrown to indicate that an unknown service exception has occurred. Either the MIME type returned by a URL connection
/// does not make sense, or the application is attempting to write to a read-only URL connection.
class UnknownServiceException : IOException
{
    /// Constructs a new `UnknownServiceException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.net.UnknownServiceException#<init>(): B23
        super(line, file);
    }

    /// Constructs a new `UnknownServiceException` with the specified detail message.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.net.UnknownServiceException#<init>(String): B3 B23
        super(msg, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.net.UnknownServiceException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.net.UnknownServiceException"; // Java's getClass().getName()
    }
}
// port:end
