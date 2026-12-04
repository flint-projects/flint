/*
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

/*
 * This file is available under and governed by the GNU General Public
 * License version 2 only, as published by the Free Software Foundation.
 * However, the following notice accompanied the original version of this
 * file:
 *
 * Written by Doug Lea with assistance from members of JCP JSR-166
 * Expert Group and released to the public domain, as explained at
 * http://creativecommons.org/publicdomain/zero/1.0/
 */
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/util/concurrent/
// RejectedExecutionException.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.RejectedExecutionException`.
module flint.java.util.concurrent.rejectedexecutionexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.util.concurrent.RejectedExecutionException sha256:7fe330f27d3e10af95d9fa7d5e5811158760ebade0eaab9dd3097722d3518307
/// Exception thrown by an `Executor` when a task cannot be accepted for execution.
class RejectedExecutionException : RuntimeException
{
    /// Constructs a `RejectedExecutionException` with no detail message. The cause is not initialized, and may
    /// subsequently be initialized by a call to `initCause`.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.util.concurrent.RejectedExecutionException#<init>(): B23
        super(line, file);
    }

    /// Constructs a `RejectedExecutionException` with the specified detail message. The cause is not initialized, and
    /// may subsequently be initialized by a call to `initCause`.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.util.concurrent.RejectedExecutionException#<init>(String): B3 B23
        super(message, file, line);
    }

    /// Constructs a `RejectedExecutionException` with the specified detail message and cause.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.util.concurrent.RejectedExecutionException#<init>(String,Throwable): B3 B23
        super(message, cause, file, line);
    }

    /// Constructs a `RejectedExecutionException` with the specified cause. The detail message is set to `(cause == null
    /// ? null : cause.toString())` (which typically contains the class and detail message of `cause`).
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.util.concurrent.RejectedExecutionException#<init>(Throwable): B3 B23
        super(cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.util.concurrent.RejectedExecutionException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.util.concurrent.RejectedExecutionException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.util.concurrent.RejectedExecutionException"; // Java's getClass().getName()
    }
}
// port:end
