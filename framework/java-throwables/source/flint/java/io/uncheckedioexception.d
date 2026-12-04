/*
 * Copyright (c) 2012, 2020, Oracle and/or its affiliates. All rights reserved.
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
// UncheckedIOException.java
// Modified by the Flint authors.

/// The Java type `java.io.UncheckedIOException`.
module flint.java.io.uncheckedioexception;

import flint.java.io.ioexception : IOException;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.internal.compiled.throwables : javaNothrowEscape;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.UncheckedIOException sha256:9eaa9f8d1e477ccd45b4a47da5ff3ee75a0c5deb1ec4caa4e56b0eadcdd9bb61
/// Wraps an `IOException` with an unchecked exception.
class UncheckedIOException : RuntimeException
{
    /// Constructs an instance of this class.
    this(string message, IOException cause, string file = __FILE__, size_t line = __LINE__) pure
    {
        import flint.java.internal.compiled.nullcheck : javaRequireNonNull;
        // port:translated java.io.UncheckedIOException#<init>(String,IOException): B3 B12 B23 B34
        super(message, javaRequireNonNull(cause), file, line);
    }

    /// Constructs an instance of this class.
    this(IOException cause, string file = __FILE__, size_t line = __LINE__) pure
    {
        import flint.java.internal.compiled.nullcheck : javaRequireNonNull;
        // port:translated java.io.UncheckedIOException#<init>(IOException): B3 B12 B23 B34
        super(javaRequireNonNull(cause), file, line);
    }

    /// Returns the cause of this exception.
    override IOException getCause() pure nothrow
    {
        import flint.java.internal.compiled.casts : javaCast;
        try
        {
            // port:translated java.io.UncheckedIOException#getCause(): B1 B2 B12 B25 B34
            return javaCast!(IOException)(super.getCause(), "java.io.IOException");
        }
        catch (Exception e)
            throw javaNothrowEscape(e);
    }

    /// Called to read the object from a stream.
    private void readObject()(imported!"flint.jdk.java.io.objectinputstream".ObjectInputStream s)
    {
        import flint.java.internal.compiled.nullcheck : throwNullPointerException;
        import flint.java.io.invalidobjectexception : InvalidObjectException;
        // port:translated java.io.UncheckedIOException#readObject(ObjectInputStream): B2 B3 B5 B7 B8 B11 B12 B22 B25 B34
        if (s is null)
            throwNullPointerException();
        s.defaultReadObject();
        Throwable cause = super.getCause();
        if (!((cast(IOException) cause) !is null))
            throw new InvalidObjectException("Cause must be an IOException");
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.UncheckedIOException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.UncheckedIOException"; // Java's getClass().getName()
    }
}
// port:end
