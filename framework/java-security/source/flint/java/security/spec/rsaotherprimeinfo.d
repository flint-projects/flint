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
// RSAOtherPrimeInfo.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAOtherPrimeInfo`.
module flint.java.security.spec.rsaotherprimeinfo;

import flint.java.math.biginteger : BigInteger;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAOtherPrimeInfo sha256:a867760c89a9ed9250cad7513c6d28d13f6837c47df0a86432eca640ce6c06dd
/// This class represents the triplet (prime, exponent, and coefficient) inside RSA's OtherPrimeInfo structure, as
/// defined in the <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. The ASN.1 syntax of RSA's
/// OtherPrimeInfo is as follows: OtherPrimeInfo ::= SEQUENCE { prime INTEGER, exponent INTEGER, coefficient INTEGER }
class RSAOtherPrimeInfo
{
    private BigInteger prime;
    private BigInteger primeExponent;
    private BigInteger crtCoefficient;

    /// Creates a new `RSAOtherPrimeInfo` given the prime, primeExponent, and crtCoefficient as defined in PKCS#1.
    this(BigInteger prime, BigInteger primeExponent, BigInteger crtCoefficient) pure
    {
        // port:translated java.security.spec.RSAOtherPrimeInfo#<init>(BigInteger,BigInteger,BigInteger): B2 B3 B5 B7 B9 B11 B19
        if (prime is null)
        {
            throw new NullPointerException("the prime parameter must be non-null");
        }
        if (primeExponent is null)
        {
            throw new NullPointerException("the primeExponent parameter must be non-null");
        }
        if (crtCoefficient is null)
        {
            throw new NullPointerException("the crtCoefficient parameter must be non-null");
        }
        this.prime = prime;
        this.primeExponent = primeExponent;
        this.crtCoefficient = crtCoefficient;
    }

    /// Returns the prime.
    final BigInteger getPrime() pure nothrow @nogc
    {
        return this.prime;
    }

    /// Returns the prime's exponent.
    final BigInteger getExponent() pure nothrow @nogc
    {
        return this.primeExponent;
    }

    /// Returns the prime's crtCoefficient.
    final BigInteger getCrtCoefficient() pure nothrow @nogc
    {
        return this.crtCoefficient;
    }
}

@("port:oracle java.security.spec.RSAOtherPrimeInfo#<init>(BigInteger,BigInteger,BigInteger)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new RSAOtherPrimeInfo(cast(BigInteger) null,
                cast(BigInteger) null, cast(BigInteger) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
