/*
 * Copyright (c) 2001, 2022, Oracle and/or its affiliates. All rights reserved.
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
// RSAMultiPrimePrivateCrtKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAMultiPrimePrivateCrtKeySpec`.
module flint.java.security.spec.rsamultiprimeprivatecrtkeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.rsaotherprimeinfo : RSAOtherPrimeInfo;
import flint.java.security.spec.rsaprivatekeyspec : RSAPrivateKeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAMultiPrimePrivateCrtKeySpec sha256:63fef29ad6dfa8d8be6387ec29352d35d8b8969a9e2d3a382aca4d88c74214e4
/// This class specifies an RSA multi-prime private key, as defined in the <a
/// href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard using the Chinese Remainder Theorem (CRT)
/// information values for efficiency.
class RSAMultiPrimePrivateCrtKeySpec : RSAPrivateKeySpec
{
    private BigInteger publicExponent;
    private BigInteger primeP;
    private BigInteger primeQ;
    private BigInteger primeExponentP;
    private BigInteger primeExponentQ;
    private BigInteger crtCoefficient;
    private RSAOtherPrimeInfo[] otherPrimeInfo;

    /// Creates a new `RSAMultiPrimePrivateCrtKeySpec`. Note that the contents of `otherPrimeInfo` are copied to protect
    /// against subsequent modification when constructing this object.
    // dfmt off
    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent,
            BigInteger primeP, BigInteger primeQ, BigInteger primeExponentP,
            BigInteger primeExponentQ, BigInteger crtCoefficient,
            RSAOtherPrimeInfo[] otherPrimeInfo)
    {
        this(modulus, publicExponent, privateExponent, primeP, primeQ, primeExponentP,
                primeExponentQ, crtCoefficient, otherPrimeInfo, null);
    }
    // dfmt on

    /// Creates a new `RSAMultiPrimePrivateCrtKeySpec` with additional key parameters. Note that the contents of
    /// `otherPrimeInfo` are copied to protect against subsequent modification when constructing this object.
    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent, BigInteger primeP,
            BigInteger primeQ, BigInteger primeExponentP,
            BigInteger primeExponentQ,
            BigInteger crtCoefficient, RSAOtherPrimeInfo[] otherPrimeInfo, AlgorithmParameterSpec keyParams)
    {
        // port:body java.security.spec.RSAMultiPrimePrivateCrtKeySpec#<init>(BigInteger,BigInteger,BigInteger,BigInteger,BigInteger,BigInteger,BigInteger,BigInteger,RSAOtherPrimeInfo[],AlgorithmParameterSpec)
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        super(modulus, privateExponent, keyParams);
        nonNull(modulus, "the modulus parameter must be non-null");
        nonNull(privateExponent, "the privateExponent parameter must be non-null");
        this.publicExponent = nonNull(publicExponent, "the publicExponent parameter must be non-null");
        this.primeP = nonNull(primeP, "the primeP parameter must be non-null");
        this.primeQ = nonNull(primeQ, "the primeQ parameter must be non-null");
        this.primeExponentP = nonNull(primeExponentP, "the primeExponentP parameter must be non-null");
        this.primeExponentQ = nonNull(primeExponentQ, "the primeExponentQ parameter must be non-null");
        this.crtCoefficient = nonNull(crtCoefficient, "the crtCoefficient parameter must be non-null");
        if (otherPrimeInfo is null)
            this.otherPrimeInfo = null;
        else if (otherPrimeInfo.length == 0)
            throw new IllegalArgumentException("the otherPrimeInfo parameter must not be empty");
        else
            this.otherPrimeInfo = otherPrimeInfo.dup;
        // port:end-body
    }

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

    /// Returns a copy of the otherPrimeInfo or null if there are only two prime factors (p and q).
    RSAOtherPrimeInfo[] getOtherPrimeInfo()
    {
        // port:translated java.security.spec.RSAMultiPrimePrivateCrtKeySpec#getOtherPrimeInfo(): B1 B2 B3 B5 B7 B12 B31 B32
        if (otherPrimeInfo is null)
            return null;
        return otherPrimeInfo.dup;
    }
}
// port:end

// Objects.requireNonNull(value, message), as the constructor checks each component.
private BigInteger nonNull(BigInteger value, string message)
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    if (value is null)
        throw new NullPointerException(message);
    return value;
}
