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

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.RC5ParameterSpec sha256:d42250f867d09222448bf10fd0c3dcfa1790ec63083010e16c45773450d9e1a9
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
        assert(0, "port:body javax.crypto.spec.RC5ParameterSpec#<init>(int,int,int,byte[],int)");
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
        assert(0, "port:body javax.crypto.spec.RC5ParameterSpec#getIV()");
        // port:end-body
    }

    /// Tests for equality between the specified object and this object. Two RC5ParameterSpec objects are considered
    /// equal if their version numbers, number of rounds, word sizes, and IVs are equal. (Two IV references are
    /// considered equal if both are `null`.)
    bool equals(Object other)
    {
        // port:body javax.crypto.spec.RC5ParameterSpec#equals(Object)
        assert(0, "port:body javax.crypto.spec.RC5ParameterSpec#equals(Object)");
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
// port:end
