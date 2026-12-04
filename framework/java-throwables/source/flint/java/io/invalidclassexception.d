/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// InvalidClassException.java
// Modified by the Flint authors.

/// The Java type `java.io.InvalidClassException`.
module flint.java.io.invalidclassexception;

import flint.java.io.objectstreamexception : ObjectStreamException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.io.InvalidClassException sha256:899ca11d476e76446684f409b93f14ee62377db5a4fff3da7b1d9df44eafd3e4
/// Thrown when the Serialization runtime detects one of the following problems with a Class. <UL> <LI> The serial
/// version of the class does not match that of the class descriptor read from the stream <LI> The class contains
/// unknown datatypes <LI> The class does not have an accessible no-arg constructor <LI> The ObjectStreamClass of an
/// enum constant does not represent an enum type <LI> Other conditions given in the <cite>Java Object Serialization
/// Specification</cite> </UL>
class InvalidClassException : ObjectStreamException
{
    /// Name of the invalid class.
    string classname;

    /// Report an InvalidClassException for the reason specified.
    this(string reason) pure nothrow @nogc
    {
        // port:translated java.io.InvalidClassException#<init>(String): B3 B23
        super(reason, __FILE__, __LINE__);
    }

    /// Constructs an InvalidClassException object.
    this(string cname, string reason, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InvalidClassException#<init>(String,String): B3 B9 B23
        super(reason, file, line);
        classname = cname;
    }

    /// Report an InvalidClassException for the reason and cause specified.
    this(string reason, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InvalidClassException#<init>(String,Throwable): B3 B23
        super(reason, cause, file, line);
    }

    /// Report an InvalidClassException for the reason and cause specified.
    // dfmt off
    this(string cname, string reason, Throwable cause, string file = __FILE__,
            size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.io.InvalidClassException#<init>(String,String,Throwable): B3 B9 B23
        super(reason, cause, file, line);
        classname = cname;
    }
    // dfmt on

    /// Produce the message and include the classname, if present.
    override string getMessage() nothrow
    {
        // port:translated java.io.InvalidClassException#getMessage(): B1 B2 B3 B5 B7 B19 B32 B34
        if (classname is null)
            return this.msg;
        else
            return (classname ~ "; ") ~ this.msg;
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.io.InvalidClassException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.io.InvalidClassException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.io.InvalidClassException"; // Java's getClass().getName()
    }
}
// port:end
