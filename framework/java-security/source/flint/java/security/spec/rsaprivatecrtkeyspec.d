/*
 * Copyright (c) 1998, 2020, Oracle and/or its affiliates. All rights reserved.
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
// RSAPrivateCrtKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAPrivateCrtKeySpec`.
module flint.java.security.spec.rsaprivatecrtkeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.rsaprivatekeyspec : RSAPrivateKeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAPrivateCrtKeySpec sha256:4ccf33404ad7d4d987b3df691819975b4d165f0475492c5613a70c6672645850
/// This class specifies an RSA private key, as defined in the <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1
/// v2.2</a> standard, using the Chinese Remainder Theorem (CRT) information values for efficiency.
class RSAPrivateCrtKeySpec : RSAPrivateKeySpec
{
    private BigInteger publicExponent;
    private BigInteger primeP;
    private BigInteger primeQ;
    private BigInteger primeExponentP;
    private BigInteger primeExponentQ;
    private BigInteger crtCoefficient;

    /// Creates a new `RSAPrivateCrtKeySpec`.
    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent, BigInteger primeP,
            BigInteger primeQ, BigInteger primeExponentP, BigInteger primeExponentQ, BigInteger crtCoefficient)
    {
        this(modulus, publicExponent, privateExponent, primeP, primeQ, primeExponentP,
                primeExponentQ, crtCoefficient, null);
    }

    /// Creates a new `RSAPrivateCrtKeySpec` with additional key parameters.
    // dfmt off
    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent,
            BigInteger primeP, BigInteger primeQ, BigInteger primeExponentP,
            BigInteger primeExponentQ, BigInteger crtCoefficient, AlgorithmParameterSpec keyParams)
    {
        super(modulus, privateExponent, keyParams);
        this.publicExponent = publicExponent;
        this.primeP = primeP;
        this.primeQ = primeQ;
        this.primeExponentP = primeExponentP;
        this.primeExponentQ = primeExponentQ;
        this.crtCoefficient = crtCoefficient;
    }
    // dfmt on

    /// Returns the public exponent.
    BigInteger getPublicExponent() pure nothrow @nogc
    {
        return this.publicExponent;
    }

    /// Returns the primeP.
    BigInteger getPrimeP() pure nothrow @nogc
    {
        return this.primeP;
    }

    /// Returns the primeQ.
    BigInteger getPrimeQ() pure nothrow @nogc
    {
        return this.primeQ;
    }

    /// Returns the primeExponentP.
    BigInteger getPrimeExponentP() pure nothrow @nogc
    {
        return this.primeExponentP;
    }

    /// Returns the primeExponentQ.
    BigInteger getPrimeExponentQ() pure nothrow @nogc
    {
        return this.primeExponentQ;
    }

    /// Returns the crtCoefficient.
    BigInteger getCrtCoefficient() pure nothrow @nogc
    {
        return this.crtCoefficient;
    }
}
// port:end
