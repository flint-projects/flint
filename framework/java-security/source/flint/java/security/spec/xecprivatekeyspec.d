/*
 * Copyright (c) 2018, Oracle and/or its affiliates. All rights reserved.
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
// XECPrivateKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.XECPrivateKeySpec`.
module flint.java.security.spec.xecprivatekeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.XECPrivateKeySpec sha256:54d6e83d9b7f35471ec27c1c4642f94efe624c7f27374aed3b126d7bf4f0391f
/// A class representing elliptic curve private keys as defined in RFC 7748, including the curve and other algorithm
/// parameters. The private key is represented as an encoded scalar value. The decoding procedure defined in the RFC
/// includes an operation that forces certain bits of the key to either 1 or 0. This operation is known as "pruning" or
/// "clamping" the private key. All arrays in this spec are unpruned, and implementations will need to prune the array
/// before using it in any numerical operations.
class XECPrivateKeySpec : KeySpec
{
    private AlgorithmParameterSpec params;
    private byte[] scalar;

    /// Construct a private key spec using the supplied parameters and encoded scalar value.
    this(AlgorithmParameterSpec params, byte[] scalar) pure
    {
        // port:translated java.security.spec.XECPrivateKeySpec#<init>(AlgorithmParameterSpec,byte[]): B2 B3 B9 B12 B18 B31
        if (params is null)
            throw new NullPointerException("params must not be null");
        this.params = params;
        this.scalar = scalar.dup;
    }

    /// Get the algorithm parameters that define the curve and other settings.
    AlgorithmParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }

    /// Get the scalar value encoded as an unpruned byte array. A new copy of the array is returned each time this
    /// method is called.
    byte[] getScalar()
    {
        // port:translated java.security.spec.XECPrivateKeySpec#getScalar(): B1 B3 B12 B31
        return scalar.dup;
    }
}
// port:end
