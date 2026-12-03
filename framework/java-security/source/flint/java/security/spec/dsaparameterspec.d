/*
 * Copyright (c) 1997, 2013, Oracle and/or its affiliates. All rights reserved.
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
// DSAParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.DSAParameterSpec`.
module flint.java.security.spec.dsaparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.dsaparams : DSAParams;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.DSAParameterSpec sha256:cfc8c90b015d464bec286d4e435398c86fd8d692fafc372d90c1a3b3abaecff4
/// This class specifies the set of parameters used with the DSA algorithm.
class DSAParameterSpec : AlgorithmParameterSpec, DSAParams
{
    package BigInteger p;
    package BigInteger q;
    package BigInteger g;

    /// Creates a new DSAParameterSpec with the specified parameter values.
    this(BigInteger p, BigInteger q, BigInteger g)
    {
        this.p = p;
        this.q = q;
        this.g = g;
    }

    /// Returns the prime `p`.
    BigInteger getP() pure nothrow @nogc
    {
        return this.p;
    }

    /// Returns the sub-prime `q`.
    BigInteger getQ() pure nothrow @nogc
    {
        return this.q;
    }

    /// Returns the base `g`.
    BigInteger getG() pure nothrow @nogc
    {
        return this.g;
    }
}
// port:end
