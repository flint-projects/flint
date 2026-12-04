/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// InvalidObjectException.java
// Modified by the Flint authors.

/// The Java type `java.io.InvalidObjectException`.
module flint.java.io.invalidobjectexception;

import flint.java.io.objectstreamexception : ObjectStreamException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.InvalidObjectException sha256:71f269a3178cc7cc6d134aabbd2ca0deb03b1d741c9332a4ca3cb4e7d0645cf8
/// Indicates that one or more deserialized objects failed validation tests. The argument should provide the reason for
/// the failure.
class InvalidObjectException : ObjectStreamException
{
    /// Constructs an `InvalidObjectException`.
    this(string reason, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InvalidObjectException#<init>(String): B3 B23
        super(reason, file, line);
    }

    /// Constructs an `InvalidObjectException` with the given reason and cause.
    this(string reason, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InvalidObjectException#<init>(String,Throwable): B3 B23
        super(reason, cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.io.InvalidObjectException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.InvalidObjectException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.InvalidObjectException"; // Java's getClass().getName()
    }
}
// port:end
