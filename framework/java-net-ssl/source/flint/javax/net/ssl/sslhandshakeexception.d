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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/net/ssl/
// SSLHandshakeException.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLHandshakeException`.
module flint.javax.net.ssl.sslhandshakeexception;

import flint.javax.net.ssl.sslexception : SSLException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLHandshakeException sha256:9fed68c2496b1e4ccd8a5d08dd932485ab2717e51aa4e67dc29ebd193f444e87
/// Indicates that the client and server could not negotiate the desired level of security. The connection is no longer
/// usable.
class SSLHandshakeException : SSLException
{
    /// Constructs an exception reporting an error found by an SSL subsystem during handshaking.
    this(string reason, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(reason, file, line);
    }

    /// Creates a `SSLHandshakeException` with the specified detail message and cause.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, cause, file, line);
    }
}
// port:end
