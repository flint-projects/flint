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

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EdECPrivateKeySpec sha256:4a9cf75c7e997dc6291d31432e9bb14ba7439c1a1e72f4e7ee4314df5f8cd896
/// A class representing elliptic curve private keys as defined in <a href="https://tools.ietf.org/html/rfc8032">RFC
/// 8032: Edwards-Curve Digital Signature Algorithm (EdDSA)</a>, including the curve and other algorithm parameters. The
/// private key is a bit string represented using a byte array. This class only supports bit string lengths that are a
/// multiple of 8.
final class EdECPrivateKeySpec : KeySpec
{
    private NamedParameterSpec params;
    private byte[] bytes;

    /// Construct a private key spec using the supplied parameters and bit string.
    this(NamedParameterSpec params, byte[] bytes)
    {
        // port:body java.security.spec.EdECPrivateKeySpec#<init>(NamedParameterSpec,byte)
        assert(0, "port:body java.security.spec.EdECPrivateKeySpec#<init>(NamedParameterSpec,byte)");
        // port:end-body
    }

    /// Get the algorithm parameters that define the curve and other settings.
    NamedParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }

    /// Get the byte array representing the private key. A new copy of the array is returned each time this method is
    /// called.
    byte[] getBytes()
    {
        // port:body java.security.spec.EdECPrivateKeySpec#getBytes()
        assert(0, "port:body java.security.spec.EdECPrivateKeySpec#getBytes()");
        // port:end-body
    }
}
// port:end
