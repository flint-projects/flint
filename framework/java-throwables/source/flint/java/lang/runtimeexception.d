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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// RuntimeException.java
// Modified by the Flint authors.

/// The Java type `java.lang.RuntimeException`.
module flint.java.lang.runtimeexception;

import flint.java.internal.compiled.throwables : JavaThrowable;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.RuntimeException sha256:712ea6075ac057fc726af7bb4cec476935844e2a39169b0c95463b8a9c8f26ce
/// `RuntimeException` is the superclass of those exceptions that can be thrown during the normal operation of the Java
/// Virtual Machine. `RuntimeException` and its subclasses are unchecked exceptions. Unchecked exceptions do not need to
/// be declared in a method or constructor's `throws` clause if they can be thrown by the execution of the method or
/// constructor and propagate outside the method or constructor boundary.
class RuntimeException : JavaThrowable
{
    /// Constructs a new runtime exception with `null` as its detail message. The cause is not initialized, and may
    /// subsequently be initialized by a call to `initCause`.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.RuntimeException#<init>(): B23
        super(null, file, line);
    }

    /// Constructs a new runtime exception with the specified detail message. The cause is not initialized, and may
    /// subsequently be initialized by a call to `initCause`.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.RuntimeException#<init>(String): B3 B23
        super(message, file, line);
    }

    /// Constructs a new runtime exception with the specified detail message and cause. Note that the detail message
    /// associated with `cause` is not automatically incorporated in this runtime exception's detail message.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.RuntimeException#<init>(String,Throwable): B3 B23
        super(message, file, line, cause);
        takeCause_();
    }

    /// Constructs a new runtime exception with the specified cause and a detail message of `(cause==null ? null :
    /// cause.toString())` (which typically contains the class and detail message of `cause`). This constructor is
    /// useful for runtime exceptions that are little more than wrappers for other throwables.
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.throwables : causeMessage;
        // port:translated java.lang.RuntimeException#<init>(Throwable): B3 B23
        super(causeMessage(cause), file, line, cause);
        takeCause_();
    }

    /// Constructs a new runtime exception with the specified detail message, cause, suppression enabled or disabled,
    /// and writable stack trace enabled or disabled.
    protected this(string message, Throwable cause, bool enableSuppression, bool writableStackTrace,
            string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.lang.RuntimeException#<init>(String,Throwable,boolean,boolean): B3 B23
        super(message, file, line, cause);
        takeCause_();
        setSuppression_(enableSuppression, writableStackTrace);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.RuntimeException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.RuntimeException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.RuntimeException"; // Java's getClass().getName()
    }
}
// port:end
