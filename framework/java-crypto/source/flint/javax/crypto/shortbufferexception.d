/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// ShortBufferException.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.ShortBufferException`.
module flint.javax.crypto.shortbufferexception;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.ShortBufferException sha256:2d51d3b96c10e500d4075761c5f1293b201fc68fbc30fce20e7f26f7a00506a9
/// This exception is thrown when an output buffer provided by the user is too short to hold the operation result.
class ShortBufferException : GeneralSecurityException
{
    /// Constructs a `ShortBufferException` with no detail message. A detail message is a `String` that describes this
    /// particular exception.
    this()
    {
        super();
    }

    /// Constructs a `ShortBufferException` with the specified detail message.
    this(string msg)
    {
        super(msg);
    }
}
// port:end
