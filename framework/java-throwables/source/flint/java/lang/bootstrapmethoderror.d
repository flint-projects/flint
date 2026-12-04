/*
 * Copyright (c) 2008, 2019, Oracle and/or its affiliates. All rights reserved.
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
// BootstrapMethodError.java
// Modified by the Flint authors.

/// The Java type `java.lang.BootstrapMethodError`.
module flint.java.lang.bootstrapmethoderror;

import flint.java.lang.linkageerror : LinkageError;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.BootstrapMethodError sha256:e5e330cbcc1efc9968336e951b445684ade9638abb6ca5f5556e77dd657fcfe3
/// Thrown to indicate that an `invokedynamic` instruction or a dynamic constant failed to resolve its bootstrap method
/// and arguments, or for `invokedynamic` instruction the bootstrap method has failed to provide a `call site` with a
/// `target` of the correct `method type`, or for a dynamic constant the bootstrap method has failed to provide a
/// constant value of the required type.
class BootstrapMethodError : LinkageError
{
    /// Constructs a `BootstrapMethodError` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.BootstrapMethodError#<init>(): B23
        super(line, file);
    }

    /// Constructs a `BootstrapMethodError` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.BootstrapMethodError#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Constructs a `BootstrapMethodError` with the specified detail message and cause.
    this(string s, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.BootstrapMethodError#<init>(String,Throwable): B3 B23
        super(s, cause, file, line);
    }

    /// Constructs a `BootstrapMethodError` with the specified cause.
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__)
    {
        import flint.java.internal.compiled.throwables : javaInitCause;
        import flint.java.internal.compiled.throwables : javaToString;
        // port:translated java.lang.BootstrapMethodError#<init>(Throwable): B2 B3 B5 B6 B12 B23
        super((cause is null) ? null : javaToString(cause), file, line);
        javaInitCause(this, cause);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.BootstrapMethodError#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.BootstrapMethodError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.BootstrapMethodError"; // Java's getClass().getName()
    }
}
// port:end
