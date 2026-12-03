/*
 * Copyright (c) 2000, 2019, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// CertPathBuilderException.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathBuilderException`.
module flint.java.security.cert.certpathbuilderexception;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathBuilderException sha256:a97418a51250a31fd2434d2e608688813257a6fcdcd8a66d185013b18e8d4f52
/// An exception indicating one of a variety of problems encountered when building a certification path with a
/// `CertPathBuilder`. A `CertPathBuilderException` provides support for wrapping exceptions. The `getCause` method
/// returns the throwable, if any, that caused this exception to be thrown. Concurrent Access Unless otherwise
/// specified, the methods defined in this class are not thread-safe. Multiple threads that need to access a single
/// object concurrently should synchronize amongst themselves and provide the necessary locking. Multiple threads each
/// manipulating separate objects need not synchronize.
class CertPathBuilderException : GeneralSecurityException
{
    /// Creates a `CertPathBuilderException` with `null` as its detail message.
    this()
    {
        super();
    }

    /// Creates a `CertPathBuilderException` with the given detail message. The detail message is a `String` that
    /// describes this particular exception in more detail.
    this(string msg)
    {
        super(msg);
    }

    /// Creates a `CertPathBuilderException` that wraps the specified throwable. This allows any exception to be
    /// converted into a `CertPathBuilderException`, while retaining information about the wrapped exception, which may
    /// be useful for debugging. The detail message is set to (`cause==null ? null : cause.toString()`) (which typically
    /// contains the class and detail message of cause).
    this(Throwable cause)
    {
        super(cause);
    }

    /// Creates a `CertPathBuilderException` with the specified detail message and cause.
    this(string msg, Throwable cause)
    {
        super(msg, cause);
    }
}
// port:end
