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
// SSLKeyException.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLKeyException`.
module flint.javax.net.ssl.sslkeyexception;

import flint.javax.net.ssl.sslexception : SSLException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLKeyException sha256:05aa7750876a439a67df355b6b579a33baf98b40988f82696fa78fbad46ba675
/// Reports a bad SSL key. Normally, this indicates misconfiguration of the server or client SSL certificate and private
/// key.
class SSLKeyException : SSLException
{
    /// Constructs an exception reporting a key management error found by an SSL subsystem.
    this(string reason, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(reason, file, line);
    }

    /// Creates a `SSLKeyException` with the specified detail message and cause.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string message, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(message, cast(Throwable) null, file, line);
    }
}
// port:end
