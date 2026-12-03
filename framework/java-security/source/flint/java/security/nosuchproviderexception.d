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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// NoSuchProviderException.java
// Modified by the Flint authors.

/// The Java type `java.security.NoSuchProviderException`.
module flint.java.security.nosuchproviderexception;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.NoSuchProviderException sha256:e88ae2ae0f4852a5ba26103071693e4f44658ad12922fd1bb455fa3dc0bf052f
/// This exception is thrown when a particular security provider is requested but is not available in the environment.
class NoSuchProviderException : GeneralSecurityException
{
    /// Constructs a `NoSuchProviderException` with no detail message. A detail message is a `String` that describes
    /// this particular exception.
    this()
    {
        super();
    }

    /// Constructs a `NoSuchProviderException` with the specified detail message. A detail message is a `String` that
    /// describes this particular exception.
    this(string msg)
    {
        super(msg);
    }
}
// port:end
