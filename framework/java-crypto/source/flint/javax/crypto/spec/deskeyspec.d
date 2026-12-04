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
// DESKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DESKeySpec`.
module flint.javax.crypto.spec.deskeyspec;

import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.internal.arrays : arrayIndexOutOfBounds;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DESKeySpec sha256:91c041209d57cca1d00e87a3fcc4f5b3f429b57b9950eacc71d6984da1f3f9d3
/// This class specifies a DES key.
class DESKeySpec : KeySpec
{
    /// The constant which defines the length of a DES key in bytes.
    enum int DES_KEY_LEN = 8;
    private byte[] key;

    /// Creates a DESKeySpec object using the first 8 bytes in key as the key material for the DES key. The bytes that
    /// constitute the DES key are those between key[0] and key[7] inclusive.
    this(byte[] key)
    {
        this(key, 0);
    }

    /// Creates a DESKeySpec object using the first 8 bytes in key, beginning at offset inclusive, as the key material
    /// for the DES key. The bytes that constitute the DES key are those between key[offset] and key[offset+7]
    /// inclusive.
    this(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#<init>(byte[],int)
        import flint.java.internal.nullcheck : throwNullPointerException;
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
        import flint.java.lang.string : decimal;

        if (key is null)
            throwNullPointerException();
        // Java's int arithmetic: a length minus a large negative offset wraps, and the key is then too short.
        if (cast(int) key.length - offset < DES_KEY_LEN)
            throw new InvalidKeyException("Wrong key size");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("arraycopy: source index " ~ decimal(
                    offset) ~ " out of bounds for byte[" ~ decimal(key.length) ~ "]");
        this.key = key[offset .. offset + DES_KEY_LEN].dup;
        // port:end-body
    }

    /// Returns the DES key material.
    byte[] getKey()
    {
        // port:translated javax.crypto.spec.DESKeySpec#getKey(): B1 B3 B12 B31
        return key.dup;
    }

    /// Checks if the given DES key material, starting at offset inclusive, is parity-adjusted.
    static bool isParityAdjusted(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#isParityAdjusted(byte[],int)
        import core.bitop : popcnt;
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

        if (key is null)
            throw new InvalidKeyException("null key");
        if (cast(int) key.length - offset < DES_KEY_LEN)
            throw new InvalidKeyException("Wrong key size");
        if (offset < 0)
            throw arrayIndexOutOfBounds(offset, cast(int) key.length);
        // Each byte of a parity-adjusted DES key has an odd number of set bits.
        foreach (b; key[offset .. offset + DES_KEY_LEN])
            if ((popcnt(cast(ubyte) b) & 1) == 0)
                return false;
        return true;
        // port:end-body
    }

    /// Checks if the given DES key material is weak or semi-weak.
    static bool isWeak(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#isWeak(byte[],int)
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

        // The 4 weak and 12 semi-weak DES keys (DESKeySpec.WEAK_KEYS).
        static immutable ubyte[DES_KEY_LEN][16] weakKeys = [
            [0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01],
            [0xFE, 0xFE, 0xFE, 0xFE, 0xFE, 0xFE, 0xFE, 0xFE],
            [0x1F, 0x1F, 0x1F, 0x1F, 0x0E, 0x0E, 0x0E, 0x0E],
            [0xE0, 0xE0, 0xE0, 0xE0, 0xF1, 0xF1, 0xF1, 0xF1],
            [0x01, 0xFE, 0x01, 0xFE, 0x01, 0xFE, 0x01, 0xFE],
            [0x1F, 0xE0, 0x1F, 0xE0, 0x0E, 0xF1, 0x0E, 0xF1],
            [0x01, 0xE0, 0x01, 0xE0, 0x01, 0xF1, 0x01, 0xF1],
            [0x1F, 0xFE, 0x1F, 0xFE, 0x0E, 0xFE, 0x0E, 0xFE],
            [0x01, 0x1F, 0x01, 0x1F, 0x01, 0x0E, 0x01, 0x0E],
            [0xE0, 0xFE, 0xE0, 0xFE, 0xF1, 0xFE, 0xF1, 0xFE],
            [0xFE, 0x01, 0xFE, 0x01, 0xFE, 0x01, 0xFE, 0x01],
            [0xE0, 0x1F, 0xE0, 0x1F, 0xF1, 0x0E, 0xF1, 0x0E],
            [0xE0, 0x01, 0xE0, 0x01, 0xF1, 0x01, 0xF1, 0x01],
            [0xFE, 0x1F, 0xFE, 0x1F, 0xFE, 0x0E, 0xFE, 0x0E],
            [0x1F, 0x01, 0x1F, 0x01, 0x0E, 0x01, 0x0E, 0x01],
            [0xFE, 0xE0, 0xFE, 0xE0, 0xFE, 0xF1, 0xFE, 0xF1],
        ];
        if (key is null)
            throw new InvalidKeyException("null key");
        if (cast(int) key.length - offset < DES_KEY_LEN)
            throw new InvalidKeyException("Wrong key size");
        if (offset < 0)
            throw arrayIndexOutOfBounds(offset, cast(int) key.length);
        foreach (ref weak; weakKeys)
        {
            bool same = true;
            foreach (j, b; weak)
                if (b != cast(ubyte) key[offset + j])
                {
                    same = false;
                    break;
                }
            if (same)
                return true;
        }
        return false;
        // port:end-body
    }

    // port:pending javax.crypto.spec.DESKeySpec#WEAK_KEYS: a constant whose initializer is not a literal
}

@("port:oracle javax.crypto.spec.DESKeySpec#<init>(byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 9 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 13 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], (-1)))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 2))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 3))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 31))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 63))));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new DESKeySpec(cast(byte[])[1], (-100)))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 255))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 256))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 65_536))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 2_147_483_647))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], int.min))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 305_419_896))));
    {
        auto thrown = collectException(new DESKeySpec(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 2))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], int.min))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 31))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], (-1)))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 0))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 31))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 7))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 65_535))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 100))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 255))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 3))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[1], 2_147_483_646))));
    {
        auto thrown = collectException(new DESKeySpec(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], 32))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[0, 1, -1], int.min))));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(cast(byte[])[127, -128], (-2_147_483_647)))));
}

@("port:oracle javax.crypto.spec.DESKeySpec#isParityAdjusted(byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 1 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 16 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 1))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], (-1)))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 2))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 3))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 10))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], 31))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 63))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 100))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 255))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 256))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 65_535))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], 65_536))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], 2_147_483_647));
        assert(threw!InvalidKeyException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], int.min))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], 305_419_896))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 254))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 254))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 100))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 255))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], 32))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], (-2_147_483_647)));
        assert(threw!InvalidKeyException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 2))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 2))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 7))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 65_535))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[1], 1000))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 63))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[127, -128], 2_147_483_647));
        assert(threw!InvalidKeyException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[], 256))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 255))));
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], (-2_147_483_647)));
        assert(threw!InvalidKeyException(thrown));
    }
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(DESKeySpec.isParityAdjusted(cast(byte[])[127, -128], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 1000))));
}

@("port:oracle javax.crypto.spec.DESKeySpec#isWeak(byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 2 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 17 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 1))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], (-1)))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 2))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 3))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 10))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 31))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 63))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 100))));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(DESKeySpec.isWeak(cast(byte[])[1], (-100)))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 255))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 256))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 65_535))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 65_536))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 2_147_483_647))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], int.min))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 305_419_896))));
    {
        auto thrown = collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 64))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 255))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 256))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 255))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 10))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 10))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 2))));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(DESKeySpec.isWeak(cast(byte[])[
        127, -128
    ], (-100)))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[127, -128], 1000))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 3))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[1], 2_147_483_646))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 32))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], (-2_147_483_647)))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[0, 1, -1], 63))));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(cast(byte[])[], 256))));
}
// port:end
