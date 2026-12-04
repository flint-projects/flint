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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// ExceptionInInitializerError.java
// Modified by the Flint authors.

/// The Java type `java.lang.ExceptionInInitializerError`.
module flint.java.lang.exceptionininitializererror;

import flint.java.lang.linkageerror : LinkageError;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.ExceptionInInitializerError sha256:01f2e30273f171d6437c4eed4994ed080654cf1a2abac9f91a794b83e76b1435
/// Signals that an unexpected exception has occurred in a static initializer. An `ExceptionInInitializerError` is
/// thrown to indicate that an exception occurred during evaluation of a static initializer or the initializer for a
/// static variable.
class ExceptionInInitializerError : LinkageError
{
    /// Constructs an `ExceptionInInitializerError` with `null` as its detail message string and with no saved throwable
    /// object. A detail message is a String that describes this particular exception.
    pragma(inline, false) this()
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file)
    {
        import flint.java.internal.compiled.throwables : javaInitCause;
        // port:translated java.lang.ExceptionInInitializerError#<init>(): B2 B12 B23
        super(line, file);
        javaInitCause(this, null);
    }

    /// Constructs a new `ExceptionInInitializerError` class by saving a reference to the `Throwable` object thrown for
    /// later retrieval by the `getException()` method. The detail message string is set to `null`.
    this(Throwable thrown, string file = __FILE__, size_t line = __LINE__)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ExceptionInInitializerError#<init>(Throwable)
        throw compilerStub("null String [B5]: R26: a null String argument");
    }

    /// Constructs an `ExceptionInInitializerError` with the specified detail message string. A detail message is a
    /// String that describes this particular exception. The detail message string is saved for later retrieval by the
    /// `Throwable.getMessage()` method. There is no saved throwable object.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.ExceptionInInitializerError#<init>(String): B2 B3 B23
        super(s, null, file, line);
    }

    /// Returns the exception that occurred during a static initialization that caused this error to be created.
    Throwable getException()
    {
        // port:translated java.lang.ExceptionInInitializerError#getException(): B1 B12 B34
        return super.getCause();
    }

    /// Reconstitutes the ExceptionInInitializerError instance from a stream and initialize the cause properly when
    /// deserializing from an older version. The getException and getCause method returns the private "exception" field
    /// in the older implementation and ExceptionInInitializerError::cause was set to null.
    private void readObject()(imported!"flint.jdk.java.io.objectinputstream".ObjectInputStream s)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ExceptionInInitializerError#readObject(ObjectInputStream)
        throw compilerStub("conversion [B5]: null to R23's Any in argument");
    }

    /// To maintain compatibility with older implementation, write a serial "exception" field with the cause as the
    /// value.
    private void writeObject()(imported!"flint.jdk.java.io.objectoutputstream".ObjectOutputStream out_)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.ExceptionInInitializerError#writeObject(ObjectOutputStream)
        throw compilerStub("conversion to Object [rulebook R23]: Ljava/lang/Throwable; is not declared");
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.ExceptionInInitializerError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.ExceptionInInitializerError"; // Java's getClass().getName()
    }

    // port:pending java.lang.ExceptionInInitializerError#serialPersistentFields: a constant whose initializer is not a literal (B45: the initializer: B3: Ljava/lang/Throwable;)
}
// port:end
