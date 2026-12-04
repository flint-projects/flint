/*
 * Copyright (c) 1996, 2020, Oracle and/or its affiliates. All rights reserved.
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
// NotSerializableException.java
// Modified by the Flint authors.

/// The Java type `java.io.NotSerializableException`.
module flint.java.io.notserializableexception;

import flint.java.io.objectstreamexception : ObjectStreamException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.NotSerializableException sha256:4154150977141bafbe621fcb24a2404df9b5f675483602ee7d7faa92071a80e5
/// Thrown when an instance is required to have a Serializable interface. The serialization runtime or the class of the
/// instance can throw this exception. The argument should be the name of the class.
class NotSerializableException : ObjectStreamException
{
    /// Constructs a NotSerializableException object with message string.
    this(string classname, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.NotSerializableException#<init>(String): B3 B23
        super(classname, file, line);
    }

    /// Constructs a NotSerializableException object.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.io.NotSerializableException#<init>(): B23
        super(line, file);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.NotSerializableException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.NotSerializableException"; // Java's getClass().getName()
    }
}
// port:end
