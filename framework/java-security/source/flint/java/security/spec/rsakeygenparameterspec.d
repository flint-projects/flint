/*
 * Copyright (c) 1999, 2022, Oracle and/or its affiliates. All rights reserved.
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
// RSAKeyGenParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.RSAKeyGenParameterSpec`.
module flint.java.security.spec.rsakeygenparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.RSAKeyGenParameterSpec sha256:eecf041e43c70bea4f5b3b69ce31902d09de5a8fd2740e877734426e447fbc2f
/// This class specifies the set of parameters used to generate an RSA key pair.
class RSAKeyGenParameterSpec : AlgorithmParameterSpec
{
    private int keysize;
    private BigInteger publicExponent;
    private AlgorithmParameterSpec keyParams;

    /// Constructs a new `RSAKeyGenParameterSpec` object from the given keysize, public-exponent value, and null key
    /// parameters.
    this(int keysize, BigInteger publicExponent)
    {
        this(keysize, publicExponent, null);
    }

    /// Constructs a new `RSAKeyGenParameterSpec` object from the given keysize, public-exponent value, and key
    /// parameters.
    this(int keysize, BigInteger publicExponent, AlgorithmParameterSpec keyParams)
    {
        this.keysize = keysize;
        this.publicExponent = publicExponent;
        this.keyParams = keyParams;
    }

    /// Returns the keysize.
    int getKeysize() const pure nothrow @nogc
    {
        return this.keysize;
    }

    /// Returns the public-exponent value.
    BigInteger getPublicExponent() pure nothrow @nogc
    {
        return this.publicExponent;
    }

    /// Returns the parameters to be associated with key.
    AlgorithmParameterSpec getKeyParams() pure nothrow @nogc
    {
        return this.keyParams;
    }

    // port:pending java.security.spec.RSAKeyGenParameterSpec#F0: a constant whose initializer is not a literal

    // port:pending java.security.spec.RSAKeyGenParameterSpec#F4: a constant whose initializer is not a literal
}
// port:end
