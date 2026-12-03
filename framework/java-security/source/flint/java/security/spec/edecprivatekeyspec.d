/*
 * Copyright (c) 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/spec/
// EdECPrivateKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.EdECPrivateKeySpec`.
module flint.java.security.spec.edecprivatekeyspec;

import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.spec.namedparameterspec : NamedParameterSpec;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EdECPrivateKeySpec sha256:1c1e21215848ed43dd52a809e5b5ac915491dddcb39f18cb2d9c6dfcf30cbc5c
/// A class representing elliptic curve private keys as defined in <a href="https://tools.ietf.org/html/rfc8032">RFC
/// 8032: Edwards-Curve Digital Signature Algorithm (EdDSA)</a>, including the curve and other algorithm parameters. The
/// private key is a bit string represented using a byte array. This class only supports bit string lengths that are a
/// multiple of 8.
final class EdECPrivateKeySpec : KeySpec
{
    private NamedParameterSpec params;
    private byte[] bytes;

    /// Construct a private key spec using the supplied parameters and bit string.
    this(NamedParameterSpec params, byte[] bytes) pure
    {
        // port:translated java.security.spec.EdECPrivateKeySpec#<init>(NamedParameterSpec,byte[]): B2 B3 B9 B12 B18 B31
        if (params is null)
            throw new NullPointerException("params must not be null");
        this.params = params;
        this.bytes = bytes.dup;
    }

    /// Get the algorithm parameters that define the curve and other settings.
    NamedParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }

    /// Get the byte array representing the private key. A new copy of the array is returned each time this method is
    /// called.
    byte[] getBytes() pure nothrow
    {
        // port:translated java.security.spec.EdECPrivateKeySpec#getBytes(): B1 B3 B12 B31
        return bytes.dup;
    }
}
// port:end
