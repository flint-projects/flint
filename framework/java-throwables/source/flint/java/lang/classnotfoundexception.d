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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// ClassNotFoundException.java
// Modified by the Flint authors.

/// The Java type `java.lang.ClassNotFoundException`.
module flint.java.lang.classnotfoundexception;

import flint.java.lang.reflectiveoperationexception : ReflectiveOperationException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.ClassNotFoundException sha256:0271fdac5457e22a32ca87e59e2ddd554e13a6120bfce5690f9fb3730d2609d2
/// Thrown when an application tries to load in a class through its string name using: The `forName` method in class
/// `Class`. The `findSystemClass` method in class `ClassLoader` . The `loadClass` method in class `ClassLoader`. but no
/// definition for the class with the specified name could be found.
class ClassNotFoundException : ReflectiveOperationException
{
    /// Constructs a `ClassNotFoundException` with no detail message.
    pragma(inline, false) this()
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ClassNotFoundException#<init>()
        throw compilerStub("reference cast [B5 B25]: (Ljava/lang/Throwable;)");
    }

    /// Constructs a `ClassNotFoundException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.ClassNotFoundException#<init>(String): B2 B3 B23
        super(s, null, file, line);
    }

    /// Constructs a `ClassNotFoundException` with the specified detail message and optional exception that was raised
    /// while loading the class.
    this(string s, Throwable ex, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.ClassNotFoundException#<init>(String,Throwable): B3 B23
        super(s, ex, file, line);
    }

    /// Returns the exception that was raised if an error occurred while attempting to load the class. Otherwise,
    /// returns `null`.
    Throwable getException()
    {
        // port:translated java.lang.ClassNotFoundException#getException(): B1 B12 B34
        return super.getCause();
    }

    /// Reconstitutes the ClassNotFoundException instance from a stream and initialize the cause properly when
    /// deserializing from an older version. The getException and getCause method returns the private "ex" field in the
    /// older implementation and ClassNotFoundException::cause was set to null.
    private void readObject()(imported!"flint.jdk.java.io.objectinputstream".ObjectInputStream s)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ClassNotFoundException#readObject(ObjectInputStream)
        throw compilerStub("conversion [B5]: null to R23's Any in argument");
    }

    /// To maintain compatibility with older implementation, write a serial "ex" field with the cause as the value.
    private void writeObject()(imported!"flint.jdk.java.io.objectoutputstream".ObjectOutputStream out_)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ClassNotFoundException#writeObject(ObjectOutputStream)
        throw compilerStub("conversion to Object [rulebook R23]: Ljava/lang/Throwable; is not declared");
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.ClassNotFoundException#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.ClassNotFoundException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.ClassNotFoundException"; // Java's getClass().getName()
    }

    // port:pending java.lang.ClassNotFoundException#serialPersistentFields: a constant whose initializer is not a literal (B45: the initializer: B3: Ljava/lang/Throwable;)
}
// port:end
