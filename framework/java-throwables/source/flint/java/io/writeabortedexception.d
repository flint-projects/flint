/*
 * Copyright (c) 1996, 2021, Oracle and/or its affiliates. All rights reserved.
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
// WriteAbortedException.java
// Modified by the Flint authors.

/// The Java type `java.io.WriteAbortedException`.
module flint.java.io.writeabortedexception;

import flint.java.io.objectstreamexception : ObjectStreamException;
import flint.java.internal.compiled.throwables : javaNothrowEscape;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.WriteAbortedException sha256:f81d5b73c143e9481605e756a2ae0ef39366924d05f9c12c4a077f14a8cd5d7b
/// Signals that one of the ObjectStreamExceptions was thrown during a write operation. Thrown during a read operation
/// when one of the ObjectStreamExceptions was thrown during a write operation. The exception that terminated the write
/// can be found in the detail field. The stream is reset to its initial state and all references to objects already
/// deserialized are discarded.
class WriteAbortedException : ObjectStreamException
{
    /// Exception that was caught while writing the ObjectStream.
    Exception detail;

    /// Constructs a WriteAbortedException with a string describing the exception and the exception causing the abort.
    this(string s, Exception ex, string file = __FILE__, size_t line = __LINE__)
    {
        import flint.java.internal.compiled.throwables : javaInitCause;
        // port:translated java.io.WriteAbortedException#<init>(String,Exception): B2 B3 B9 B12 B23
        super(s, file, line);
        javaInitCause(this, null);
        detail = ex;
    }

    /// Produce the message and include the message from the nested exception, if there is one.
    override string getMessage() nothrow
    {
        import flint.java.internal.compiled.throwables : javaToString;
        try
        {
            // port:translated java.io.WriteAbortedException#getMessage(): B1 B2 B3 B5 B7 B12 B19 B34
            if (detail is null)
                return this.msg;
            else
                return (this.msg ~ "; ") ~ javaToString(detail);
        }
        catch (Exception e)
            throw javaNothrowEscape(e);
    }

    /// Returns the exception that terminated the operation (the cause).
    override Throwable getCause() pure nothrow
    {
        // port:translated java.io.WriteAbortedException#getCause(): B1 B3
        return detail;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.WriteAbortedException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.WriteAbortedException"; // Java's getClass().getName()
    }
}
// port:end
