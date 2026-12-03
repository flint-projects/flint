/*
 * Copyright (c) 2012, 2019, Oracle and/or its affiliates. All rights reserved.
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
// DSAGenParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.DSAGenParameterSpec`.
module flint.java.security.spec.dsagenparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.runtimeexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.DSAGenParameterSpec sha256:c166a04ea021c3d81de4e3bc04f30fc76a4f90a4b78a8d6bdcb1b2127e9bc13f
/// This immutable class specifies the set of parameters used for generating DSA parameters as specified in <a
/// href="http://csrc.nist.gov/publications/fips/fips186-3/fips_186-3.pdf">FIPS 186-3 Digital Signature Standard
/// (DSS)</a>.
final class DSAGenParameterSpec : AlgorithmParameterSpec
{
    private int pLen;
    private int qLen;
    private int seedLen;

    /// Creates a domain parameter specification for DSA parameter generation using `primePLen` and `subprimeQLen`. The
    /// value of `subprimeQLen` is also used as the default length of the domain parameter seed in bits.
    this(int primePLen, int subprimeQLen)
    {
        this(primePLen, subprimeQLen, subprimeQLen);
    }

    /// Creates a domain parameter specification for DSA parameter generation using `primePLen`, `subprimeQLen`, and
    /// `seedLen`.
    this(int primePLen, int subprimeQLen, int seedLen) pure
    {
        // port:translated java.security.spec.DSAGenParameterSpec#<init>(int,int,int): B2 B3 B5 B7 B9 B10 B11 B15
        switch (primePLen)
        {
        case 1024:
            if (subprimeQLen != 160)
            {
                throw new IllegalArgumentException("subprimeQLen must be 160 when primePLen=1024");
            }
            break;
        case 2048:
            if ((subprimeQLen != 224) && (subprimeQLen != 256))
            {
                throw new IllegalArgumentException("subprimeQLen must be 224 or 256 when primePLen=2048");
            }
            break;
        case 3072:
            if (subprimeQLen != 256)
            {
                throw new IllegalArgumentException("subprimeQLen must be 256 when primePLen=3072");
            }
            break;
        default:
            throw new IllegalArgumentException("primePLen must be 1024, 2048, or 3072");
        }
        if (seedLen < subprimeQLen)
        {
            throw new IllegalArgumentException("seedLen must be equal to or greater than subprimeQLen");
        }
        pLen = primePLen;
        qLen = subprimeQLen;
        this.seedLen = seedLen;
    }

    /// Returns the desired length of the prime P of the to-be-generated DSA domain parameters in bits.
    int getPrimePLength() const pure nothrow @nogc
    {
        return this.pLen;
    }

    /// Returns the desired length of the sub-prime Q of the to-be-generated DSA domain parameters in bits.
    int getSubprimeQLength() const pure nothrow @nogc
    {
        return this.qLen;
    }

    /// Returns the desired length of the domain parameter seed in bits.
    int getSeedLength() const pure nothrow @nogc
    {
        return this.seedLen;
    }
}

@("port:oracle java.security.spec.DSAGenParameterSpec#<init>(int,int,int)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(new DSAGenParameterSpec(0, 0, 0))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1, 1, 1))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec((-1), (-1), (-1)))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2, 2, 2))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(3, 3, 3))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(7, 7, 7))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(10, 10, 10))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(31, 31, 31))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(32, 32, 32))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(63, 63, 63))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(64, 64, 64))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(100, 100, 100))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec((-100), (-100),
            (-100)))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(255, 255, 255))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(256, 256, 256))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1000, 1000, 1000))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(65_535, 65_535, 65_535))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(65_536, 65_536, 65_536))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2_147_483_647, 2_147_483_647,
            2_147_483_647))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(int.min, int.min,
            int.min))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2_147_483_646, 2_147_483_646,
            2_147_483_646))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec((-2_147_483_647), (-2_147_483_647),
            (-2_147_483_647)))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(305_419_896, 305_419_896,
            305_419_896))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec((-305_419_896), (-305_419_896),
            (-305_419_896)))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1023, 1023, 1023))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1024, 1024, 1024))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1025, 1025, 1025))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(159, 159, 159))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(160, 160, 160))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(161, 161, 161))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2047, 2047, 2047))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2048, 2048, 2048))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(2049, 2049, 2049))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(223, 223, 223))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(224, 224, 224))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(225, 225, 225))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(257, 257, 257))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(3071, 3071, 3071))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(3072, 3072, 3072))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(3073, 3073, 3073))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(3072, 10, 100))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(7, (-2_147_483_647),
            225))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(159, 2047, int.min))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(1025, 31, 305_419_896))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(225, 225, 159))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(224, 2, 63))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(100, 1, 1025))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(new DSAGenParameterSpec(257, 3072,
            (-2_147_483_647)))) is typeid(IllegalArgumentException));
}
// port:end
