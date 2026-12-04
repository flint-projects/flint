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
// InternalError.java
// Modified by the Flint authors.

/// The Java type `java.lang.InternalError`.
module flint.java.lang.internalerror;

import flint.java.lang.virtualmachineerror : VirtualMachineError;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.InternalError sha256:41820afbea5f3a2be50de562b676dde98624cf02df81dd7962b1deac88a756cd
/// Thrown to indicate some unexpected internal error has occurred in the Java Virtual Machine.
class InternalError : VirtualMachineError
{
    /// Constructs an `InternalError` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.InternalError#<init>(): B23
        super(line, file);
    }

    /// Constructs an `InternalError` with the specified detail message.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.InternalError#<init>(String): B3 B23
        super(message, file, line);
    }

    /// Constructs an `InternalError` with the specified detail message and cause. Note that the detail message
    /// associated with `cause` is not automatically incorporated in this error's detail message.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.InternalError#<init>(String,Throwable): B3 B23
        super(message, cause, file, line);
    }

    /// Constructs an `InternalError` with the specified cause and a detail message of `(cause==null ? null :
    /// cause.toString())` (which typically contains the class and detail message of `cause`).
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.lang.InternalError#<init>(Throwable): B3 B23
        super(cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.InternalError#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.InternalError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.InternalError"; // Java's getClass().getName()
    }
}
// port:end
