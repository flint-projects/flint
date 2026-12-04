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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/io/
// InterruptedIOException.java
// Modified by the Flint authors.

/// The Java type `java.io.InterruptedIOException`.
module flint.java.io.interruptedioexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.InterruptedIOException sha256:83888237855bccd731474fc8923503a02257425b362dcd7381cd49c67a76467e
/// Signals that an I/O operation has been interrupted. An `InterruptedIOException` is thrown to indicate that an input
/// or output transfer has been terminated because the thread performing it was interrupted. The field
/// `bytesTransferred` indicates how many bytes were successfully transferred before the interruption occurred.
class InterruptedIOException : IOException
{
    /// Constructs an `InterruptedIOException` with `null` as its error detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.io.InterruptedIOException#<init>(): B23
        super(line, file);
    }

    /// Constructs an `InterruptedIOException` with the specified detail message. The string `s` can be retrieved later
    /// by the `java.lang.Throwable.getMessage` method of class `java.lang.Throwable`.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InterruptedIOException#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Reports how many bytes had been transferred as part of the I/O operation before it was interrupted.
    int bytesTransferred;

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.InterruptedIOException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.InterruptedIOException"; // Java's getClass().getName()
    }
}
// port:end
