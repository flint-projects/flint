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
// RC2ParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.RC2ParameterSpec`.
module flint.javax.crypto.spec.rc2parameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.internal.arrays : checkIndex;
import flint.java.internal.arrays : checkSize;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.RC2ParameterSpec sha256:d9c039da3f460758e38481adf8ced816161086b182f6de48d14d88c7276349f2
/// This class specifies the parameters used with the <a href="http://www.ietf.org/rfc/rfc2268.txt">RC2</a> algorithm.
/// The parameters consist of an effective key size and optionally an 8-byte initialization vector (IV) (only in
/// feedback mode). This class can be used to initialize a `Cipher` object that implements the RC2 algorithm.
class RC2ParameterSpec : AlgorithmParameterSpec
{
    mixin JavaObject;

    private byte[] iv = null;
    private int effectiveKeyBits;

    /// Constructs a parameter set for RC2 from the given effective key size (in bits).
    this(int effectiveKeyBits)
    {
        this.effectiveKeyBits = effectiveKeyBits;
    }

    /// Constructs a parameter set for RC2 from the given effective key size (in bits) and an 8-byte IV. The bytes that
    /// constitute the IV are those between `iv[0]` and `iv[7]` inclusive.
    this(int effectiveKeyBits, byte[] iv)
    {
        this(effectiveKeyBits, iv, 0);
    }

    /// Constructs a parameter set for RC2 from the given effective key size (in bits) and IV. The IV is taken from
    /// `iv`, starting at `offset` inclusive. The bytes that constitute the IV are those between `iv[offset]` and
    /// `iv[offset+7]` inclusive.
    this(int effectiveKeyBits, byte[] iv, int offset)
    {
        // port:body javax.crypto.spec.RC2ParameterSpec#<init>(int,byte[],int)
        assert(0, "port:body javax.crypto.spec.RC2ParameterSpec#<init>(int,byte[],int)");
        // port:end-body
    }

    /// Returns the effective key size in bits.
    int getEffectiveKeyBits() const pure nothrow @nogc
    {
        return this.effectiveKeyBits;
    }

    /// Returns the IV or null if this parameter set does not contain an IV.
    byte[] getIV()
    {
        // port:body javax.crypto.spec.RC2ParameterSpec#getIV()
        assert(0, "port:body javax.crypto.spec.RC2ParameterSpec#getIV()");
        // port:end-body
    }

    /// Tests for equality between the specified object and this object. Two RC2ParameterSpec objects are considered
    /// equal if their effective key sizes and IVs are equal. (Two IV references are considered equal if both are
    /// `null`.)
    bool equals(Object other)
    {
        // port:body javax.crypto.spec.RC2ParameterSpec#equals(Object)
        assert(0, "port:body javax.crypto.spec.RC2ParameterSpec#equals(Object)");
        // port:end-body
    }

    /// Calculates a hash code value for the object. Objects that are equal will also have the same hashcode.
    int hashCode()
    {
        // port:translated javax.crypto.spec.RC2ParameterSpec#hashCode(): B1 B2 B3 B4 B5 B7 B8 B9 B10 B31 B32
        int retval = 0;
        if (iv !is null)
        {
            for (int i = 1; i < (cast(int) iv.length); i++)
            {
                retval += (iv[checkIndex(i, iv.length)] * i);
            }
        }
        return retval + effectiveKeyBits;
    }
}
// port:end
