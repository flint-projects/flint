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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// IllegalArgumentException.java
// Modified by the Flint authors.

/// The Java type `java.lang.IllegalArgumentException`.
module flint.java.lang.illegalargumentexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.IllegalArgumentException sha256:5711263d6ee424483db0fdc317191df8a9f87b600705ed39bf24628adda9b1ed
/// Thrown to indicate that a method has been passed an illegal or inappropriate argument.
class IllegalArgumentException : RuntimeException
{
    /// Constructs an `IllegalArgumentException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.IllegalArgumentException#<init>(): B23
        super(line, file);
    }

    /// Constructs an `IllegalArgumentException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.IllegalArgumentException#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Constructs a new exception with the specified detail message and cause. Note that the detail message associated
    /// with `cause` is not automatically incorporated in this exception's detail message.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.IllegalArgumentException#<init>(String,Throwable): B3 B23
        super(message, cause, file, line);
    }

    /// Constructs a new exception with the specified cause and a detail message of `(cause==null ? null :
    /// cause.toString())` (which typically contains the class and detail message of `cause`). This constructor is
    /// useful for exceptions that are little more than wrappers for other throwables (for example,
    /// `java.security.PrivilegedActionException`).
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.lang.IllegalArgumentException#<init>(Throwable): B3 B23
        super(cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.IllegalArgumentException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.IllegalArgumentException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.IllegalArgumentException"; // Java's getClass().getName()
    }
}
// port:end
