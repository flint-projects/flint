/*
 * Copyright (c) 1995, 2019, Oracle and/or its affiliates. All rights reserved.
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
// ProtocolException.java
// Modified by the Flint authors.

/// The Java type `java.net.ProtocolException`.
module flint.java.net.protocolexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.net.ProtocolException sha256:79d11042bfbd024657b21b6f6bd14f4797cbaaceb8227d9526f08334da76e29b
/// Thrown to indicate that there is an error in the underlying protocol, such as a TCP error.
class ProtocolException : IOException
{
    /// Constructs a new `ProtocolException` with the specified detail message.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.net.ProtocolException#<init>(String): B3 B23
        super(message, file, line);
    }

    /// Constructs a new `ProtocolException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.net.ProtocolException#<init>(): B23
        super(line, file);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.net.ProtocolException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.net.ProtocolException"; // Java's getClass().getName()
    }
}
// port:end
