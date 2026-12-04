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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/
// CloneNotSupportedException.java
// Modified by the Flint authors.

/// The Java type `java.lang.CloneNotSupportedException`.
module flint.java.lang.clonenotsupportedexception;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.lang.CloneNotSupportedException sha256:35c958fe9455998b5385b88a3ad3cfc4e86acaa5511e309f41a48c79a7b74325
/// Thrown to indicate that the `clone` method in class `Object` has been called to clone an object, but that the
/// object's class does not implement the `Cloneable` interface. Applications that override the `clone` method can also
/// throw this exception to indicate that an object could not or should not be cloned.
class CloneNotSupportedException : Exception
{
    /// Constructs a `CloneNotSupportedException` with no detail message.
    this()(string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(line, file);
    }

    /// R8: the no-argument constructor's body, with the caller's file and line; a subclass's
    /// no-argument constructor calls it as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow
    {
        // port:body java.lang.CloneNotSupportedException#<init>()
        super(null, file, line);
        // port:end-body
    }

    /// Constructs a `CloneNotSupportedException` with the specified detail message.
    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(s, file, line);
    }
}

@("port:oracle java.lang.CloneNotSupportedException#<init>()")
unittest
{
    new CloneNotSupportedException();
}
// port:end
