/*
 * Copyright (c) 1994, 2020, Oracle and/or its affiliates. All rights reserved.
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
// NumberFormatException.java
// Modified by the Flint authors.

/// The Java type `java.lang.NumberFormatException`.
module flint.java.lang.numberformatexception;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.NumberFormatException sha256:b66a4e50bed7e74584ca6e129a8a8427083ec97201a5e6aab0ac8126ac88cb2c
/// Thrown to indicate that the application has attempted to convert a string to one of the numeric types, but that the
/// string does not have the appropriate format.
class NumberFormatException : IllegalArgumentException
{
    /// Constructs a `NumberFormatException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.NumberFormatException#<init>(): B23
        super(line, file);
    }

    /// Constructs a `NumberFormatException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.NumberFormatException#<init>(String): B3 B23
        super(s, file, line);
    }

    /// Factory method for making a `NumberFormatException` given the specified input which caused the error.
    package static NumberFormatException forInputString(string s, int radix) pure nothrow
    {
        import flint.java.internal.compiled.strings : javaString;
        // port:translated java.lang.NumberFormatException#forInputString(String,int): B1 B2 B3 B5 B6 B12 B19
        return new NumberFormatException((("For input string: \"" ~ s) ~ "\"") ~ ((radix == 10)
                ? "" : (" under radix " ~ javaString(radix))));
    }

    /// Factory method for making a `NumberFormatException` given the specified input which caused the error.
    package static NumberFormatException forCharSequence()(
            imported!"flint.jdk.java.lang.charsequence".CharSequence s, int beginIndex, int endIndex, int errorIndex)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.NumberFormatException#forCharSequence(CharSequence,int,int,int)
        throw compilerStub(
                "string conversion [B4]: of Ljava/lang/CharSequence; (String.valueOf's rules, a B4 follow-up)");
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.NumberFormatException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.NumberFormatException"; // Java's getClass().getName()
    }
}
// port:end
