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
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.arrays : checkIndex;
import flint.java.internal.arrays : checkSize;
import flint.java.lang.javaobject : JavaObject;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.RC2ParameterSpec sha256:6e93b30c8f164d46c35f62c03a74443d9e1c7e4c7b6996563c5b2c7636e101f6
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
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
        import flint.java.lang.string : decimal;

        enum int blockSize = 8;
        this.effectiveKeyBits = effectiveKeyBits;
        if (iv is null)
            throw new IllegalArgumentException("IV missing");
        // Java's int arithmetic: a length minus a large negative offset wraps, and the IV is then too short.
        if (cast(int) iv.length - offset < blockSize)
            throw new IllegalArgumentException("IV too short");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("arraycopy: source index " ~ decimal(
                    offset) ~ " out of bounds for byte[" ~ decimal(iv.length) ~ "]");
        this.iv = iv[offset .. offset + blockSize].dup;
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
        return iv is null ? null : iv.dup;
        // port:end-body
    }

    /// Tests for equality between the specified object and this object. Two RC2ParameterSpec objects are considered
    /// equal if their effective key sizes and IVs are equal. (Two IV references are considered equal if both are
    /// `null`.)
    bool equals(Object other)
    {
        // port:body javax.crypto.spec.RC2ParameterSpec#equals(Object)
        if (other is this)
            return true;
        auto that = cast(RC2ParameterSpec) other;
        // Arrays.equals: both IVs absent, or both present with the same bytes.
        return that !is null && effectiveKeyBits == that.effectiveKeyBits && (iv is null) == (that.iv is null)
            && iv == that.iv;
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

@("port:oracle javax.crypto.spec.RC2ParameterSpec#<init>(int,byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 3 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 19 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(1, cast(byte[])[], 1))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec((-1), cast(byte[])[
        1
    ], (-1)))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(2, cast(byte[])[
        0, 1, -1
    ], 2))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(3, cast(byte[])[
        127, -128
    ], 3))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(10, cast(byte[])[], 10))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(31, cast(byte[])[1], 31))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(32, cast(byte[])[
        0, 1, -1
    ], 32))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(63, cast(byte[])[
        127, -128
    ], 63))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(100, cast(byte[])[], 100))));
    {
        auto thrown = collectException(new RC2ParameterSpec((-100), cast(byte[])[1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(255, cast(byte[])[
        0, 1, -1
    ], 255))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(256, cast(byte[])[
        127, -128
    ], 256))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(65_535, cast(byte[])[
    ], 65_535))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(65_536, cast(byte[])[
        1
    ], 65_536))));
    {
        auto thrown = collectException(new RC2ParameterSpec(2_147_483_647, cast(byte[])[0, 1, -1], 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec(int.min, cast(byte[])[127, -128], int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec(305_419_896, cast(byte[])[1], 305_419_896));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec((-305_419_896), cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(8, cast(byte[])[
        127, -128
    ], 8))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(256, cast(byte[])[
        0, 1, -1
    ], 7))));
    {
        auto thrown = collectException(new RC2ParameterSpec(1000, cast(byte[])[0, 1, -1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec((-100), cast(byte[])[
        1
    ], 65_536))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(63, cast(byte[])[1], 65_536))));
    {
        auto thrown = collectException(new RC2ParameterSpec(100, cast(byte[])[1], (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec(2_147_483_646, cast(byte[])[127, -128], 256));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec(9, cast(byte[])[0, 1, -1], 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(64, cast(byte[])[1], 2_147_483_646))));
    {
        auto thrown = collectException(new RC2ParameterSpec(2_147_483_647, cast(byte[])[127, -128], 255));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new RC2ParameterSpec(65_535, cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(65_535, cast(byte[])[
    ], 65_535))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(2_147_483_646, cast(byte[])[
    ], 9))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec((-1), cast(byte[])[], 63))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(9, cast(byte[])[
        0, 1, -1
    ], 0))));
    assert(threw!IllegalArgumentException(collectException(new RC2ParameterSpec(31, cast(byte[])[
        0, 1, -1
    ], 31))));
}

@("port:oracle javax.crypto.spec.RC2ParameterSpec#equals(Object)")
unittest
{
    assert(!new RC2ParameterSpec(0).equals(null));
    assert(!new RC2ParameterSpec(1).equals(null));
    assert(!new RC2ParameterSpec((-1)).equals(null));
    assert(!new RC2ParameterSpec(2).equals(null));
    assert(!new RC2ParameterSpec(3).equals(null));
    assert(!new RC2ParameterSpec(7).equals(null));
    assert(!new RC2ParameterSpec(10).equals(null));
    assert(!new RC2ParameterSpec(31).equals(null));
    assert(!new RC2ParameterSpec(32).equals(null));
    assert(!new RC2ParameterSpec(63).equals(null));
    assert(!new RC2ParameterSpec(64).equals(null));
    assert(!new RC2ParameterSpec(100).equals(null));
    assert(!new RC2ParameterSpec((-100)).equals(null));
    assert(!new RC2ParameterSpec(255).equals(null));
    assert(!new RC2ParameterSpec(256).equals(null));
    assert(!new RC2ParameterSpec(1000).equals(null));
    assert(!new RC2ParameterSpec(65_535).equals(null));
    assert(!new RC2ParameterSpec(65_536).equals(null));
    assert(!new RC2ParameterSpec(2_147_483_647).equals(null));
    assert(!new RC2ParameterSpec(int.min).equals(null));
    assert(!new RC2ParameterSpec(2_147_483_646).equals(null));
    assert(!new RC2ParameterSpec((-2_147_483_647)).equals(null));
    assert(!new RC2ParameterSpec(305_419_896).equals(null));
    assert(!new RC2ParameterSpec((-305_419_896)).equals(null));
}

@("port:oracle javax.crypto.spec.RC2ParameterSpec#getIV()")
unittest
{
    assert(new RC2ParameterSpec(0).getIV().length == 0);
    assert(new RC2ParameterSpec(1).getIV().length == 0);
    assert(new RC2ParameterSpec((-1)).getIV().length == 0);
    assert(new RC2ParameterSpec(2).getIV().length == 0);
    assert(new RC2ParameterSpec(3).getIV().length == 0);
    assert(new RC2ParameterSpec(7).getIV().length == 0);
    assert(new RC2ParameterSpec(10).getIV().length == 0);
    assert(new RC2ParameterSpec(31).getIV().length == 0);
    assert(new RC2ParameterSpec(32).getIV().length == 0);
    assert(new RC2ParameterSpec(63).getIV().length == 0);
    assert(new RC2ParameterSpec(64).getIV().length == 0);
    assert(new RC2ParameterSpec(100).getIV().length == 0);
    assert(new RC2ParameterSpec((-100)).getIV().length == 0);
    assert(new RC2ParameterSpec(255).getIV().length == 0);
    assert(new RC2ParameterSpec(256).getIV().length == 0);
    assert(new RC2ParameterSpec(1000).getIV().length == 0);
    assert(new RC2ParameterSpec(65_535).getIV().length == 0);
    assert(new RC2ParameterSpec(65_536).getIV().length == 0);
    assert(new RC2ParameterSpec(2_147_483_647).getIV().length == 0);
    assert(new RC2ParameterSpec(int.min).getIV().length == 0);
    assert(new RC2ParameterSpec(2_147_483_646).getIV().length == 0);
    assert(new RC2ParameterSpec((-2_147_483_647)).getIV().length == 0);
    assert(new RC2ParameterSpec(305_419_896).getIV().length == 0);
    assert(new RC2ParameterSpec((-305_419_896)).getIV().length == 0);
}

@("port:oracle javax.crypto.spec.RC2ParameterSpec#hashCode()")
unittest
{
    assert(new RC2ParameterSpec(0).hashCode() == 0);
    assert(new RC2ParameterSpec(1).hashCode() == 1);
    assert(new RC2ParameterSpec((-1)).hashCode() == (-1));
    assert(new RC2ParameterSpec(2).hashCode() == 2);
    assert(new RC2ParameterSpec(3).hashCode() == 3);
    assert(new RC2ParameterSpec(7).hashCode() == 7);
    assert(new RC2ParameterSpec(10).hashCode() == 10);
    assert(new RC2ParameterSpec(31).hashCode() == 31);
    assert(new RC2ParameterSpec(32).hashCode() == 32);
    assert(new RC2ParameterSpec(63).hashCode() == 63);
    assert(new RC2ParameterSpec(64).hashCode() == 64);
    assert(new RC2ParameterSpec(100).hashCode() == 100);
    assert(new RC2ParameterSpec((-100)).hashCode() == (-100));
    assert(new RC2ParameterSpec(255).hashCode() == 255);
    assert(new RC2ParameterSpec(256).hashCode() == 256);
    assert(new RC2ParameterSpec(1000).hashCode() == 1000);
    assert(new RC2ParameterSpec(65_535).hashCode() == 65_535);
    assert(new RC2ParameterSpec(65_536).hashCode() == 65_536);
    assert(new RC2ParameterSpec(2_147_483_647).hashCode() == 2_147_483_647);
    assert(new RC2ParameterSpec(int.min).hashCode() == int.min);
    assert(new RC2ParameterSpec(2_147_483_646).hashCode() == 2_147_483_646);
    assert(new RC2ParameterSpec((-2_147_483_647)).hashCode() == (-2_147_483_647));
    assert(new RC2ParameterSpec(305_419_896).hashCode() == 305_419_896);
    assert(new RC2ParameterSpec((-305_419_896)).hashCode() == (-305_419_896));
}
// port:end
