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

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAOtherPrimeInfo sha256:3f68d1a5e1ef13670c8a265bba96b778516123740560a212ab40e05da968f2ad
/// This class represents the triplet (prime, exponent, and coefficient) inside RSA's OtherPrimeInfo structure, as
/// defined in the <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. The ASN.1 syntax of RSA's
/// OtherPrimeInfo is as follows: OtherPrimeInfo ::= SEQUENCE { prime INTEGER, exponent INTEGER, coefficient INTEGER }
class RSAOtherPrimeInfo
{
    private BigInteger prime;
    private BigInteger primeExponent;
    private BigInteger crtCoefficient;

    /// Creates a new `RSAOtherPrimeInfo` given the prime, primeExponent, and crtCoefficient as defined in PKCS#1.
    this(BigInteger prime, BigInteger primeExponent, BigInteger crtCoefficient)
    {
        // port:body java.security.spec.RSAOtherPrimeInfo#<init>(BigInteger,BigInteger,BigInteger)
        assert(0, "port:body java.security.spec.RSAOtherPrimeInfo#<init>(BigInteger,BigInteger,BigInteger)");
        // port:end-body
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
// port:end
