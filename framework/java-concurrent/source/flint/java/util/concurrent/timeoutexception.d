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
// TimeoutException.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.TimeoutException`.
module flint.java.util.concurrent.timeoutexception;

import flint.java.internal.compiled.throwables : JavaThrowable;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.util.concurrent.TimeoutException sha256:63e5eef4992c3e996126ab330c661028b93de08426c72bf9ae2d27f168a44fa4
/// Exception thrown when a blocking operation times out. Blocking operations for which a timeout is specified need a
/// means to indicate that the timeout has occurred. For many such operations it is possible to return a value that
/// indicates timeout; when that is not possible or desirable then `TimeoutException` should be declared and thrown.
class TimeoutException : JavaThrowable
{
    /// Constructs a `TimeoutException` with no specified detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.util.concurrent.TimeoutException#<init>(): B23
        super(null, file, line);
    }

    /// Constructs a `TimeoutException` with the specified detail message.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.util.concurrent.TimeoutException#<init>(String): B3 B23
        super(message, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.util.concurrent.TimeoutException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.util.concurrent.TimeoutException"; // Java's getClass().getName()
    }
}
// port:end
