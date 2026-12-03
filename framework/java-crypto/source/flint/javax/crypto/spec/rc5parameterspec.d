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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// RC5ParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.RC5ParameterSpec`.
module flint.javax.crypto.spec.rc5parameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.internal.arrays : checkIndex;
import flint.java.internal.arrays : checkSize;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.RC5ParameterSpec sha256:e605d0206c60584dd0728ebf7c7e08ca285bca5bdbd1ce1ec0c65cce9a195569
/// This class specifies the parameters used with the <a href="https://tools.ietf.org/html/rfc2040">RC5</a> algorithm.
/// The parameters consist of a version number, a rounds count, a word size, and optionally an initialization vector
/// (IV) (only in feedback mode). This class can be used to initialize a `Cipher` object that implements the RC5
/// algorithm as supplied by <a href="http://www.rsa.com">RSA Security LLC</a>, or any parties authorized by RSA
/// Security.
class RC5ParameterSpec : AlgorithmParameterSpec
{
    mixin JavaObject;

    private byte[] iv = null;
    private int version_;
    private int rounds;
    private int wordSize;

    /// Constructs a parameter set for RC5 from the given version, number of rounds and word size (in bits).
    this(int version_, int rounds, int wordSize)
    {
        this.version_ = version_;
        this.rounds = rounds;
        this.wordSize = wordSize;
    }

    /// Constructs a parameter set for RC5 from the given version, number of rounds, word size (in bits), and IV. Note
    /// that the size of the IV (block size) must be twice the word size. The bytes that constitute the IV are those
    /// between `iv[0]` and `iv[2*(wordSize/8)-1]` inclusive.
    this(int version_, int rounds, int wordSize, byte[] iv)
    {
        this(version_, rounds, wordSize, iv, 0);
    }

    /// Constructs a parameter set for RC5 from the given version, number of rounds, word size (in bits), and IV. The IV
    /// is taken from `iv`, starting at `offset` inclusive. Note that the size of the IV (block size), starting at
    /// `offset` inclusive, must be twice the word size. The bytes that constitute the IV are those between `iv[offset]`
    /// and `iv[offset+2*(wordSize/8)-1]` inclusive.
    this(int version_, int rounds, int wordSize, byte[] iv, int offset)
    {
        // port:body javax.crypto.spec.RC5ParameterSpec#<init>(int,int,int,byte[],int)
        this.version_ = version_;
        this.rounds = rounds;
        this.wordSize = wordSize;
        if (iv is null)
            throw new IllegalArgumentException("IV missing");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("offset is negative");
        const int blockSize = (wordSize / 8) * 2;
        // Java's int arithmetic: a length minus a large negative offset wraps, and the IV is then too short.
        if (cast(int) iv.length - offset < blockSize)
            throw new IllegalArgumentException("IV too short");
        this.iv = new byte[checkSize(blockSize)];
        this.iv[] = iv[offset .. offset + blockSize];
        // port:end-body
    }

    /// Returns the version.
    int getVersion() const pure nothrow @nogc
    {
        return this.version_;
    }

    /// Returns the number of rounds.
    int getRounds() const pure nothrow @nogc
    {
        return this.rounds;
    }

    /// Returns the word size in bits.
    int getWordSize() const pure nothrow @nogc
    {
        return this.wordSize;
    }

    /// Returns the IV or null if this parameter set does not contain an IV.
    byte[] getIV()
    {
        // port:body javax.crypto.spec.RC5ParameterSpec#getIV()
        return iv is null ? null : iv.dup;
        // port:end-body
    }

    /// Tests for equality between the specified object and this object. Two RC5ParameterSpec objects are considered
    /// equal if their version numbers, number of rounds, word sizes, and IVs are equal. (Two IV references are
    /// considered equal if both are `null`.)
    bool equals(Object other)
    {
        // port:body javax.crypto.spec.RC5ParameterSpec#equals(Object)
        if (other is this)
            return true;
        auto that = cast(RC5ParameterSpec) other;
        // Arrays.equals: both IVs absent, or both present with the same bytes.
        return that !is null && version_ == that.version_ && rounds == that.rounds
            && wordSize == that.wordSize && (iv is null) == (that.iv is null) && iv == that.iv;
        // port:end-body
    }

    /// Calculates a hash code value for the object. Objects that are equal will also have the same hashcode.
    int hashCode()
    {
        // port:translated javax.crypto.spec.RC5ParameterSpec#hashCode(): B1 B2 B3 B4 B5 B7 B8 B9 B10 B31 B32
        int retval = 0;
        if (iv !is null)
        {
            for (int i = 1; i < (cast(int) iv.length); i++)
            {
                retval += (iv[checkIndex(i, iv.length)] * i);
            }
        }
        retval += ((version_ + rounds) + wordSize);
        return retval;
    }
}

@("port:oracle javax.crypto.spec.RC5ParameterSpec#equals(Object)")
unittest
{
    assert(!new RC5ParameterSpec(0, 0, 0).equals(null));
    assert(!new RC5ParameterSpec(1, 1, 1).equals(null));
    assert(!new RC5ParameterSpec((-1), (-1), (-1)).equals(null));
    assert(!new RC5ParameterSpec(2, 2, 2).equals(null));
    assert(!new RC5ParameterSpec(3, 3, 3).equals(null));
    assert(!new RC5ParameterSpec(7, 7, 7).equals(null));
    assert(!new RC5ParameterSpec(10, 10, 10).equals(null));
    assert(!new RC5ParameterSpec(31, 31, 31).equals(null));
    assert(!new RC5ParameterSpec(32, 32, 32).equals(null));
    assert(!new RC5ParameterSpec(63, 63, 63).equals(null));
    assert(!new RC5ParameterSpec(64, 64, 64).equals(null));
    assert(!new RC5ParameterSpec(100, 100, 100).equals(null));
    assert(!new RC5ParameterSpec((-100), (-100), (-100)).equals(null));
    assert(!new RC5ParameterSpec(255, 255, 255).equals(null));
    assert(!new RC5ParameterSpec(256, 256, 256).equals(null));
    assert(!new RC5ParameterSpec(1000, 1000, 1000).equals(null));
    assert(!new RC5ParameterSpec(65_535, 65_535, 65_535).equals(null));
    assert(!new RC5ParameterSpec(65_536, 65_536, 65_536).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_647, 2_147_483_647, 2_147_483_647).equals(null));
    assert(!new RC5ParameterSpec(int.min, int.min, int.min).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_646, 2_147_483_646, 2_147_483_646).equals(null));
    assert(!new RC5ParameterSpec((-2_147_483_647), (-2_147_483_647), (-2_147_483_647)).equals(null));
    assert(!new RC5ParameterSpec(305_419_896, 305_419_896, 305_419_896).equals(null));
    assert(!new RC5ParameterSpec((-305_419_896), (-305_419_896), (-305_419_896)).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_647, (-305_419_896), 64).equals(null));
    assert(!new RC5ParameterSpec((-2_147_483_647), 64, 3).equals(null));
    assert(!new RC5ParameterSpec(64, 63, 7).equals(null));
    assert(!new RC5ParameterSpec(65_536, (-2_147_483_647), (-305_419_896)).equals(null));
    assert(!new RC5ParameterSpec((-100), 1, 0).equals(null));
    assert(!new RC5ParameterSpec(64, 65_535, 305_419_896).equals(null));
    assert(!new RC5ParameterSpec(1, 0, 100).equals(null));
    assert(!new RC5ParameterSpec(int.min, (-1), int.min).equals(null));
    assert(!new RC5ParameterSpec((-305_419_896), 305_419_896, (-305_419_896)).equals(null));
    assert(!new RC5ParameterSpec(63, (-305_419_896), 1).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_646, 305_419_896, (-1)).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_646, 100, 32).equals(null));
    assert(!new RC5ParameterSpec(256, 2, (-2_147_483_647)).equals(null));
    assert(!new RC5ParameterSpec(1000, 3, int.min).equals(null));
    assert(!new RC5ParameterSpec(65_536, 63, int.min).equals(null));
    assert(!new RC5ParameterSpec(65_536, 256, 1000).equals(null));
    assert(!new RC5ParameterSpec(32, 2, 2_147_483_647).equals(null));
    assert(!new RC5ParameterSpec(65_536, (-1), 31).equals(null));
    assert(!new RC5ParameterSpec(63, 0, 32).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_647, 2, 64).equals(null));
    assert(!new RC5ParameterSpec(256, (-2_147_483_647), 3).equals(null));
    assert(!new RC5ParameterSpec(2_147_483_647, 65_536, 0).equals(null));
    assert(!new RC5ParameterSpec(int.min, 31, (-2_147_483_647)).equals(null));
    assert(!new RC5ParameterSpec(3, 100, (-2_147_483_647)).equals(null));
}

@("port:oracle javax.crypto.spec.RC5ParameterSpec#hashCode()")
unittest
{
    assert(new RC5ParameterSpec(0, 0, 0).hashCode() == 0);
    assert(new RC5ParameterSpec(1, 1, 1).hashCode() == 3);
    assert(new RC5ParameterSpec((-1), (-1), (-1)).hashCode() == (-3));
    assert(new RC5ParameterSpec(2, 2, 2).hashCode() == 6);
    assert(new RC5ParameterSpec(3, 3, 3).hashCode() == 9);
    assert(new RC5ParameterSpec(7, 7, 7).hashCode() == 21);
    assert(new RC5ParameterSpec(10, 10, 10).hashCode() == 30);
    assert(new RC5ParameterSpec(31, 31, 31).hashCode() == 93);
    assert(new RC5ParameterSpec(32, 32, 32).hashCode() == 96);
    assert(new RC5ParameterSpec(63, 63, 63).hashCode() == 189);
    assert(new RC5ParameterSpec(64, 64, 64).hashCode() == 192);
    assert(new RC5ParameterSpec(100, 100, 100).hashCode() == 300);
    assert(new RC5ParameterSpec((-100), (-100), (-100)).hashCode() == (-300));
    assert(new RC5ParameterSpec(255, 255, 255).hashCode() == 765);
    assert(new RC5ParameterSpec(256, 256, 256).hashCode() == 768);
    assert(new RC5ParameterSpec(1000, 1000, 1000).hashCode() == 3000);
    assert(new RC5ParameterSpec(65_535, 65_535, 65_535).hashCode() == 196_605);
    assert(new RC5ParameterSpec(65_536, 65_536, 65_536).hashCode() == 196_608);
    assert(new RC5ParameterSpec(2_147_483_647, 2_147_483_647, 2_147_483_647).hashCode() == 2_147_483_645);
    assert(new RC5ParameterSpec(int.min, int.min, int.min).hashCode() == int.min);
    assert(new RC5ParameterSpec(2_147_483_646, 2_147_483_646, 2_147_483_646).hashCode() == 2_147_483_642);
    assert(new RC5ParameterSpec((-2_147_483_647), (-2_147_483_647), (-2_147_483_647)).hashCode() == (-2_147_483_645));
    assert(new RC5ParameterSpec(305_419_896, 305_419_896, 305_419_896).hashCode() == 916_259_688);
    assert(new RC5ParameterSpec((-305_419_896), (-305_419_896), (-305_419_896)).hashCode() == (-916_259_688));
    assert(new RC5ParameterSpec(3, 10, 65_536).hashCode() == 65_549);
    assert(new RC5ParameterSpec(100, 64, 65_536).hashCode() == 65_700);
    assert(new RC5ParameterSpec(3, 2_147_483_647, 63).hashCode() == (-2_147_483_583));
    assert(new RC5ParameterSpec(2, 32, 64).hashCode() == 98);
    assert(new RC5ParameterSpec(100, 65_536, 2_147_483_647).hashCode() == (-2_147_418_013));
    assert(new RC5ParameterSpec(255, 2_147_483_647, 65_535).hashCode() == (-2_147_417_859));
    assert(new RC5ParameterSpec(65_535, (-1), 2_147_483_647).hashCode() == (-2_147_418_115));
    assert(new RC5ParameterSpec(int.min, 1000, 1000).hashCode() == (-2_147_481_648));
    assert(new RC5ParameterSpec(0, 0, 10).hashCode() == 10);
    assert(new RC5ParameterSpec(1000, 256, 1000).hashCode() == 2256);
    assert(new RC5ParameterSpec(31, (-2_147_483_647), 10).hashCode() == (-2_147_483_606));
    assert(new RC5ParameterSpec(255, 2, 65_535).hashCode() == 65_792);
    assert(new RC5ParameterSpec(int.min, 255, 64).hashCode() == (-2_147_483_329));
    assert(new RC5ParameterSpec(65_535, (-2_147_483_647), 32).hashCode() == (-2_147_418_080));
    assert(new RC5ParameterSpec(2, 32, 2).hashCode() == 36);
    assert(new RC5ParameterSpec(1000, 65_536, 63).hashCode() == 66_599);
    assert(new RC5ParameterSpec((-100), 2, (-305_419_896)).hashCode() == (-305_419_994));
    assert(new RC5ParameterSpec(32, (-1), 2_147_483_646).hashCode() == (-2_147_483_619));
    assert(new RC5ParameterSpec((-100), 100, 2_147_483_647).hashCode() == 2_147_483_647);
    assert(new RC5ParameterSpec(2_147_483_646, 2_147_483_647, 0).hashCode() == (-3));
    assert(new RC5ParameterSpec(65_536, 2_147_483_647, 3).hashCode() == (-2_147_418_110));
    assert(new RC5ParameterSpec(10, 64, 32).hashCode() == 106);
    assert(new RC5ParameterSpec(0, 1000, (-100)).hashCode() == 900);
    assert(new RC5ParameterSpec(int.min, 2, 10).hashCode() == (-2_147_483_636));
}
// port:end
