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
// RSAPrivateKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAPrivateKeySpec`.
module flint.java.security.spec.rsaprivatekeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAPrivateKeySpec sha256:91bd5a6ee00fb550a8c126730ce3ad4ab80e4716a731e3a48027d51ea8c59c33
/// This class specifies an RSA private key.
class RSAPrivateKeySpec : KeySpec
{
    private BigInteger modulus;
    private BigInteger privateExponent;
    private AlgorithmParameterSpec params;

    /// Creates a new RSAPrivateKeySpec.
    this(BigInteger modulus, BigInteger privateExponent)
    {
        this(modulus, privateExponent, null);
    }

    /// Creates a new RSAPrivateKeySpec with additional key parameters.
    this(BigInteger modulus, BigInteger privateExponent, AlgorithmParameterSpec params)
    {
        this.modulus = modulus;
        this.privateExponent = privateExponent;
        this.params = params;
    }

    /// Returns the modulus.
    BigInteger getModulus() pure nothrow @nogc
    {
        return this.modulus;
    }

    /// Returns the private exponent.
    BigInteger getPrivateExponent() pure nothrow @nogc
    {
        return this.privateExponent;
    }

    /// Returns the parameters associated with this key, may be null if not present.
    AlgorithmParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }
}
// port:end
