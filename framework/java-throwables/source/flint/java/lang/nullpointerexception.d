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
// NullPointerException.java
// Modified by the Flint authors.

/// The Java type `java.lang.NullPointerException`.
module flint.java.lang.nullpointerexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.NullPointerException sha256:0b92edab2381e126cf4dd570f9cac93e36e7f119cc4bb2d18e3232154646b16d
/// Thrown when an application attempts to use `null` in a case where an object is required. These include: Calling the
/// instance method of a `null` object. Accessing or modifying the field of a `null` object. Taking the length of `null`
/// as if it were an array. Accessing or modifying the slots of `null` as if it were an array. Throwing `null` as if it
/// were a `Throwable` value. Applications should throw instances of this class to indicate other illegal uses of the
/// `null` object. `NullPointerException` objects may be constructed by the virtual machine as if `Throwable, boolean,
/// boolean) suppression were disabled and/or the stack trace was not writable`.
class NullPointerException : RuntimeException
{
    /// Constructs a `NullPointerException` with no detail message.
    pragma(inline, false) this() pure nothrow @nogc
    {
        this(size_t.max, null);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow @nogc
    {
        // port:translated java.lang.NullPointerException#<init>(): B23
        super(line, file);
        fillInStackTraceUnlocked();
    }

    /// Constructs a `NullPointerException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.lang.NullPointerException#<init>(String): B3 B23
        super(s, file, line);
        fillInStackTraceUnlocked();
    }

    private int extendedMessageState;
    private string extendedMessage;

    /// {@inheritDoc}
    Throwable fillInStackTrace()
    {
        import flint.java.internal.compiled.throwables : extendedNPEMessage;
        // port:translated java.lang.NullPointerException#fillInStackTrace(): B1 B2 B3 B5 B7 B9 B12 B34
        if (extendedMessageState == 0)
        {
            extendedMessageState = 1;
        }
        else if (extendedMessageState == 1)
        {
            extendedMessage = extendedNPEMessage();
            extendedMessageState = 2;
        }
        return this;
    }

    /// Returns the detail message string of this throwable. If a non-null message was supplied in a constructor it is
    /// returned. Otherwise, an implementation specific message or `null` is returned.
    override string getMessage() nothrow
    {
        import flint.java.internal.compiled.throwables : extendedNPEMessage;
        // port:translated java.lang.NullPointerException#getMessage(): B1 B2 B3 B5 B7 B8 B9 B12 B32 B34
        string message = this.msg;
        if (message is null)
        {
            {
                if (extendedMessageState == 1)
                {
                    extendedMessage = extendedNPEMessage();
                    extendedMessageState = 2;
                }
                return extendedMessage;
            }
        }
        return message;
    }

    private final Throwable fillInStackTraceUnlocked() pure nothrow @nogc
    {
        import flint.java.internal.compiled.throwables : extendedNPEMessage;
        // port:translated java.lang.NullPointerException#fillInStackTrace()@unlocked: B1 B2 B3 B5 B7 B9 B12 B34
        if (extendedMessageState == 0)
        {
            extendedMessageState = 1;
        }
        else if (extendedMessageState == 1)
        {
            extendedMessage = extendedNPEMessage();
            extendedMessageState = 2;
        }
        return this;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.NullPointerException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.NullPointerException"; // Java's getClass().getName()
    }

    // port:pending java.lang.NullPointerException#getExtendedNPEMessage(): a native method
}
// port:end
