/*
 * Copyright (c) 2004, 2019, Oracle and/or its affiliates. All rights reserved.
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
// EnumConstantNotPresentException.java
// Modified by the Flint authors.

/// The Java type `java.lang.EnumConstantNotPresentException`.
module flint.java.lang.enumconstantnotpresentexception;

import flint.java.lang.runtimeexception : RuntimeException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.EnumConstantNotPresentException sha256:72634d3179cab9179666acaf52d28bedf9741248b62d51622c0d56a0694cf0de
/// Thrown when an application tries to access an enum constant by name and the enum type contains no constant with the
/// specified name. This exception can be thrown by the `API used to read annotations reflectively`.
class EnumConstantNotPresentException : RuntimeException
{
    /// The name of the missing enum constant.
    private string constantName_;

    /// Returns the name of the missing enum constant.
    string constantName()
    {
        // port:translated java.lang.EnumConstantNotPresentException#constantName(): B1 B3
        return constantName_;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.EnumConstantNotPresentException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.EnumConstantNotPresentException"; // Java's getClass().getName()
    }

    // port:pending java.lang.EnumConstantNotPresentException#<init>(Class,String): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.EnumConstantNotPresentException#enumType: Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.lang.EnumConstantNotPresentException#enumType(): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)
}
// port:end
