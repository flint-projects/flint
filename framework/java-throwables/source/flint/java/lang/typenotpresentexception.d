/*
 * Copyright (c) 2003, 2020, Oracle and/or its affiliates. All rights reserved.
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
// TypeNotPresentException.java
// Modified by the Flint authors.

/// The Java type `java.lang.TypeNotPresentException`.
module flint.java.lang.typenotpresentexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.TypeNotPresentException sha256:a5f72774b87b11f3801780f6d68de9a531d4299c3e43d4b10c0bfaf8def1fd96
/// Thrown when an application tries to access a type using a string representing the type's name, but no definition for
/// the type with the specified name can be found. This exception differs from `ClassNotFoundException` in that
/// `ClassNotFoundException` is a checked exception, whereas this exception is unchecked. Note that this exception may
/// be used when undefined type variables are accessed as well as when types (e.g., classes, interfaces or annotation
/// types) are loaded. In particular, this exception can be thrown by the `API used to read annotations reflectively`.
class TypeNotPresentException : RuntimeException
{
    /// The type name.
    private string typeName_;

    /// Constructs a `TypeNotPresentException` for the named type with the specified cause.
    this(string typeName, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        // port:translated java.lang.TypeNotPresentException#<init>(String,Throwable): B2 B3 B9 B19 B23
        super(("Type " ~ typeName) ~ " not present", cause, file, line);
        typeName_ = typeName;
    }

    /// Returns the fully qualified name of the unavailable type.
    string typeName()
    {
        // port:translated java.lang.TypeNotPresentException#typeName(): B1 B3
        return typeName_;
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.TypeNotPresentException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.TypeNotPresentException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.TypeNotPresentException"; // Java's getClass().getName()
    }
}
// port:end
