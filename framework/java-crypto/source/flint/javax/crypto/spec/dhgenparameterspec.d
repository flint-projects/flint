/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// DHGenParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DHGenParameterSpec`.
module flint.javax.crypto.spec.dhgenparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DHGenParameterSpec sha256:291f45ac263e9792dded8060675c007e0223b572bb22423094bad53a3326b8e4
/// This class specifies the set of parameters used for generating Diffie-Hellman (system) parameters for use in
/// Diffie-Hellman key agreement. This is typically done by a central authority. The central authority, after computing
/// the parameters, must send this information to the parties looking to agree on a secret key.
class DHGenParameterSpec : AlgorithmParameterSpec
{
    private int primeSize;
    private int exponentSize;

    /// Constructs a parameter set for the generation of Diffie-Hellman (system) parameters. The constructed parameter
    /// set can be used to initialize an `AlgorithmParameterGenerator` object for the generation of Diffie-Hellman
    /// parameters.
    this(int primeSize, int exponentSize)
    {
        this.primeSize = primeSize;
        this.exponentSize = exponentSize;
    }

    /// Returns the size in bits of the prime modulus.
    int getPrimeSize() const pure nothrow @nogc
    {
        return this.primeSize;
    }

    /// Returns the size in bits of the random exponent (private value).
    int getExponentSize() const pure nothrow @nogc
    {
        return this.exponentSize;
    }
}
// port:end
