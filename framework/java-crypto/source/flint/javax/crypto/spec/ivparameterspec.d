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
// IvParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.IvParameterSpec`.
module flint.javax.crypto.spec.ivparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.arrays : checkSize;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.IvParameterSpec sha256:359f06355938890d6f2b221413fe7939a6e0222c5a200f0226f3a577521f4631
/// This class specifies an initialization vector (IV). Examples which use IVs are ciphers in feedback mode, e.g., DES
/// in CBC mode and RSA ciphers with OAEP encoding operation.
class IvParameterSpec : AlgorithmParameterSpec
{
    private byte[] iv;

    /// Creates an IvParameterSpec object using the bytes in iv as the IV.
    this(byte[] iv)
    {
        // port:body javax.crypto.spec.IvParameterSpec#<init>(byte[])
        import flint.java.internal.nullcheck : throwNullPointerException;

        if (iv is null)
            throwNullPointerException();
        this(iv, 0, cast(int) iv.length);
        // port:end-body
    }

    /// Creates an IvParameterSpec object using the first len bytes in iv, beginning at offset inclusive, as the IV. The
    /// bytes that constitute the IV are those between iv[offset] and iv[offset+len-1] inclusive.
    this(byte[] iv, int offset, int len)
    {
        // port:body javax.crypto.spec.IvParameterSpec#<init>(byte[],int,int)
        if (iv is null)
            throw new IllegalArgumentException("IV missing");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("offset is negative");
        if (len < 0)
            throw new ArrayIndexOutOfBoundsException("len is negative");
        if (cast(long) iv.length - offset < len)
            throw new IllegalArgumentException("IV buffer too short for given offset/length combination");
        this.iv = iv[offset .. offset + len].dup;
        // port:end-body
    }

    /// Returns the initialization vector (IV).
    byte[] getIV()
    {
        // port:body javax.crypto.spec.IvParameterSpec#getIV()
        return this.iv.dup;
        // port:end-body
    }
}

@("port:oracle javax.crypto.spec.IvParameterSpec#<init>(byte[])")
unittest
{
    // R26: 1 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 1 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    new IvParameterSpec(cast(byte[])[1]);
    new IvParameterSpec(cast(byte[])[0, 1, -1]);
    new IvParameterSpec(cast(byte[])[127, -128]);
}

@("port:oracle javax.crypto.spec.IvParameterSpec#<init>(byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 2 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 20 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 1, 1))));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new IvParameterSpec(cast(byte[])[1], (-1), (-1)))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 2, 2))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        127, -128
    ], 3, 3))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 10, 10))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[1], 31, 31))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 32, 32))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        127, -128
    ], 63, 63))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 100, 100))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[1], (-100), (-100)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 255, 255))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        127, -128
    ], 256, 256))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 65_535, 65_535))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[1], 65_536, 65_536))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[0, 1, -1], 2_147_483_647, 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[127, -128], int.min, int.min));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[0, 1, -1], (-305_419_896), (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        127, -128
    ], 100, 100))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[0, 1, -1], (-100), (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 31, 65_535))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[1], 2_147_483_647, 1))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[1], 2, 65_536))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 305_419_896, 3))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 2, 65_536))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 32, 10))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[0, 1, -1], 305_419_896, 0));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[
        0, 1, -1
    ], 100, 0))));
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 31, 1))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[], 2_147_483_646, 2_147_483_646));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new IvParameterSpec(cast(byte[])[], 32, 2_147_483_647))));
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[1], 2, (-305_419_896)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[127, -128], 256, 65_535));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[0, 1, -1], 0, 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new IvParameterSpec(cast(byte[])[127, -128], (-305_419_896), (-1)));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
}
// port:end
