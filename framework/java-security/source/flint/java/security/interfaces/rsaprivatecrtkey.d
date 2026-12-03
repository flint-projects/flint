/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/interfaces/
// RSAPrivateCrtKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.RSAPrivateCrtKey`.
module flint.java.security.interfaces.rsaprivatecrtkey;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.rsaprivatekey : RSAPrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.RSAPrivateCrtKey sha256:dacf82db5d0d2bdadc558294e306deb08f2e23de1bae84829444c16ee18d776e
/// The interface to an RSA private key, as defined in the <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1
/// v2.2</a> standard, using the Chinese Remainder Theorem (CRT) information values.
interface RSAPrivateCrtKey : RSAPrivateKey
{
    /// The type fingerprint that is set to indicate serialization compatibility with a previous version of the type.
    enum long serialVersionUID = -5_682_214_253_527_700_368L;

    /// Returns the public exponent.
    BigInteger getPublicExponent();

    /// Returns the primeP.
    BigInteger getPrimeP();

    /// Returns the primeQ.
    BigInteger getPrimeQ();

    /// Returns the primeExponentP.
    BigInteger getPrimeExponentP();

    /// Returns the primeExponentQ.
    BigInteger getPrimeExponentQ();

    /// Returns the crtCoefficient.
    BigInteger getCrtCoefficient();
}
// port:end
