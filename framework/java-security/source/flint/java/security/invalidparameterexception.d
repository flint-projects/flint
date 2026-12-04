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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/InvalidParameterException.java.
module flint.java.security.invalidparameterexception;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

/// Thrown when an invalid parameter is passed to a method, such as a key size a key pair generator doesn't support.
class InvalidParameterException : IllegalArgumentException
{
    /// Constructs an `InvalidParameterException` with no detail message.
    this() pure nothrow
    {
        super();
    }

    /// Constructs an `InvalidParameterException` with the specified detail message.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructs an `InvalidParameterException` with the specified detail message and cause.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Constructs an `InvalidParameterException` with the specified cause; the detail message is
    /// `cause.toString()`, or null when the cause is null.
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__)
    {
        super(cause, file, line);
    }
}

@("InvalidParameterException: an IllegalArgumentException with Java's constructors")
unittest
{
    IllegalArgumentException e = new InvalidParameterException("Wrong keysize");
    assert(e.msg == "Wrong keysize");
    assert(new InvalidParameterException().msg is null);
}
