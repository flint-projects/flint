/*
 * Copyright (c) 1998, 2018, Oracle and/or its affiliates. All rights reserved.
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
// RSAPublicKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAPublicKeySpec`.
module flint.java.security.spec.rsapublickeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAPublicKeySpec sha256:2d32941d569261aa4d568aefa253eb1c3ad33e5ac4b23f0429d9a790c04ec981
/// This class specifies an RSA public key.
class RSAPublicKeySpec : KeySpec
{
    private BigInteger modulus;
    private BigInteger publicExponent;
    private AlgorithmParameterSpec params;

    /// Creates a new RSAPublicKeySpec.
    this(BigInteger modulus, BigInteger publicExponent)
    {
        this(modulus, publicExponent, null);
    }

    /// Creates a new RSAPublicKeySpec with additional key parameters.
    this(BigInteger modulus, BigInteger publicExponent, AlgorithmParameterSpec params)
    {
        this.modulus = modulus;
        this.publicExponent = publicExponent;
        this.params = params;
    }

    /// Returns the modulus.
    BigInteger getModulus() pure nothrow @nogc
    {
        return this.modulus;
    }

    /// Returns the public exponent.
    BigInteger getPublicExponent() pure nothrow @nogc
    {
        return this.publicExponent;
    }

    /// Returns the parameters associated with this key, may be null if not present.
    AlgorithmParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }
}
// port:end
