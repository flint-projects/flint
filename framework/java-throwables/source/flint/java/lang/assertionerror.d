/*
 * Copyright (c) 2000, 2020, Oracle and/or its affiliates. All rights reserved.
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
// AssertionError.java
// Modified by the Flint authors.

/// The Java type `java.lang.AssertionError`.
module flint.java.lang.assertionerror;

import flint.java.lang.error : Error_;
import flint.java.lang.object : Object_;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.AssertionError sha256:36dabaf4d98327a98b0ee9c38ffe50ff025df88309cf2b7aa3b61eef35218996
/// Thrown to indicate that an assertion has failed. The seven one-argument public constructors provided by this class
/// ensure that the assertion error returned by the invocation: new AssertionError(expression) has as its detail message
/// the string conversion of expression (as defined in section {@jls 5.1.11} of <cite>The Java Language
/// Specification</cite>), regardless of the type of expression.
class AssertionError : Error_
{
    /// Constructs an AssertionError with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.AssertionError#<init>(): B23
        super(line, file);
    }

    /// This internal constructor does no processing on its string argument, even if it is a null reference. The public
    /// constructors will never call this constructor with a null argument.
    private this(string detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.AssertionError#<init>(String): B3 B23
        super(detailMessage, file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified object, which is converted to a
    /// string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>. If the specified
    /// object is an instance of `Throwable`, it becomes the cause of the newly constructed assertion error.
    this(Object_ detailMessage, string file = __FILE__, size_t line = __LINE__)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.AssertionError#<init>(Object)
        throw compilerStub("member of a language type [rulebook]: java.lang.String#valueOf(Object)");
    }

    /// Constructs an AssertionError with its detail message derived from the specified `boolean`, which is converted to
    /// a string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this(bool detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.AssertionError#<init>(boolean): B3 B12 B23
        this(javaString(detailMessage), file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified `char`, which is converted to a
    /// string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this(wchar detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.AssertionError#<init>(char): B3 B12 B23
        this(javaString(detailMessage), file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified `int`, which is converted to a
    /// string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this(int detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.AssertionError#<init>(int): B3 B12 B23
        this(javaString(detailMessage), file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified `long`, which is converted to a
    /// string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this(long detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.AssertionError#<init>(long): B3 B12 B23
        this(javaString(detailMessage), file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified `float`, which is converted to a
    /// string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this()(float detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaFloatingString;
        // port:translated java.lang.AssertionError#<init>(float): B3 B12 B23
        this(javaFloatingString(detailMessage), file, line);
    }

    /// Constructs an AssertionError with its detail message derived from the specified `double`, which is converted to
    /// a string as defined in section {@jls 5.1.11} of <cite>The Java Language Specification</cite>.
    this()(double detailMessage, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaFloatingString;
        // port:translated java.lang.AssertionError#<init>(double): B3 B12 B23
        this(javaFloatingString(detailMessage), file, line);
    }

    /// Constructs a new `AssertionError` with the specified detail message and cause. Note that the detail message
    /// associated with `cause` is not automatically incorporated in this error's detail message.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.AssertionError#<init>(String,Throwable): B3 B23
        super(message, cause, file, line);
    }

    this()(string message, typeof(null) cause, string file = __FILE__, size_t line = __LINE__)
    {
        // compiler:forward java.lang.AssertionError#<init>(String,Throwable)@null
        this(message, cast(Throwable) null, file, line);
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.AssertionError#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.AssertionError"; // Java's getClass().getName()
    }
}
// port:end
