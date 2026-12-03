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
// DESedeKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DESedeKeySpec`.
module flint.javax.crypto.spec.desedekeyspec;

import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DESedeKeySpec sha256:6b3a15ada6954a62c38413ce0ea06211f525a5ea25b8e6c9e67c3646141e5293
/// This class specifies a DES-EDE ("triple-DES") key.
class DESedeKeySpec : KeySpec
{
    /// The constant which defines the length of a DESede key in bytes.
    enum int DES_EDE_KEY_LEN = 24;
    private byte[] key;

    /// Creates a DESedeKeySpec object using the first 24 bytes in key as the key material for the DES-EDE key. The
    /// bytes that constitute the DES-EDE key are those between key[0] and key[23] inclusive
    this(byte[] key)
    {
        this(key, 0);
    }

    /// Creates a DESedeKeySpec object using the first 24 bytes in key, beginning at offset inclusive, as the key
    /// material for the DES-EDE key. The bytes that constitute the DES-EDE key are those between key[offset] and
    /// key[offset+23] inclusive.
    this(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESedeKeySpec#<init>(byte[],int)
        import flint.java.internal.nullcheck : throwNullPointerException;
        import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
        import flint.java.lang.string : decimal;

        if (key is null)
            throwNullPointerException();
        // Java's int arithmetic: a length minus a large negative offset wraps, and the key is then too short.
        if (cast(int) key.length - offset < DES_EDE_KEY_LEN)
            throw new InvalidKeyException("Wrong key size");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("arraycopy: source index " ~ decimal(
                    offset) ~ " out of bounds for byte[" ~ decimal(key.length) ~ "]");
        this.key = key[offset .. offset + DES_EDE_KEY_LEN].dup;
        // port:end-body
    }

    /// Returns the DES-EDE key.
    byte[] getKey()
    {
        // port:translated javax.crypto.spec.DESedeKeySpec#getKey(): B1 B3 B12 B31
        return key.dup;
    }

    /// Checks if the given DES-EDE key, starting at offset inclusive, is parity-adjusted.
    static bool isParityAdjusted(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESedeKeySpec#isParityAdjusted(byte[],int)
        import flint.java.internal.nullcheck : throwNullPointerException;
        import flint.javax.crypto.spec.deskeyspec : DESKeySpec;

        if (key is null)
            throwNullPointerException();
        if (cast(int) key.length - offset < DES_EDE_KEY_LEN)
            throw new InvalidKeyException("Wrong key size");
        return DESKeySpec.isParityAdjusted(key, offset) && DESKeySpec.isParityAdjusted(key,
                offset + 8) && DESKeySpec.isParityAdjusted(key, offset + 16);
        // port:end-body
    }
}

@("port:oracle javax.crypto.spec.DESedeKeySpec#<init>(byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 9 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 15 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], (-1)))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 2))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 3))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 31))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 63))));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new DESedeKeySpec(cast(byte[])[1], (-100)))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 255))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 256))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 65_536))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 2_147_483_647))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], int.min))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 305_419_896))));
    {
        auto thrown = collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 23))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 0))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 23))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], (-2_147_483_647)))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 2))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 31))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 64))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 7))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 255))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], int.min))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 25))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 32))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[127, -128], 256))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[0, 1, -1], 25))));
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(cast(byte[])[1], 24))));
}

@("port:oracle javax.crypto.spec.DESedeKeySpec#isParityAdjusted(byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 13 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 19 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], (-1)))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 2))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 3))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], 31))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 32))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 63))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 255))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 256))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], 65_536))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], 2_147_483_647));
        assert(threw!InvalidKeyException(thrown));
    }
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[127, -128], int.min));
        assert(threw!InvalidKeyException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], 305_419_896))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 23))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], 8))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        0, 1, -1
    ], 9))));
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 15))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[0, 1, -1], int.min));
        assert(threw!InvalidKeyException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[
        127, -128
    ], 15))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], (-1)))));
    {
        auto thrown = collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!InvalidKeyException(collectException(DESedeKeySpec.isParityAdjusted(cast(byte[])[1], 10))));
}
// port:end
