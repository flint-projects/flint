/*
 * Copyright (c) 2011, 2018, Oracle and/or its affiliates. All rights reserved.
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
// GCMParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.GCMParameterSpec`.
module flint.javax.crypto.spec.gcmparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.arrays : checkSize;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.GCMParameterSpec sha256:d74d348e8fd0228407d8f8d47b2cb05c8f8be625ba7f608d04b36f891448270d
/// Specifies the set of parameters required by a `javax.crypto.Cipher` using the Galois/Counter Mode (GCM) mode. Simple
/// block cipher modes (such as CBC) generally require only an initialization vector (such as `IvParameterSpec`), but
/// GCM needs these parameters: `IV`: Initialization Vector (IV) `tLen`: length (in bits) of authentication tag T In
/// addition to the parameters described here, other GCM inputs/output (Additional Authenticated Data (AAD), Keys, block
/// ciphers, plain/ciphertext and authentication tags) are handled in the `Cipher` class. Please see <a
/// href="http://www.ietf.org/rfc/rfc5116.txt"> RFC 5116 </a> for more information on the Authenticated Encryption with
/// Associated Data (AEAD) algorithm, and <a href= "http://csrc.nist.gov/publications/nistpubs/800-38D/SP-800-38D.pdf">
/// NIST Special Publication 800-38D</a>, "NIST Recommendation for Block Cipher Modes of Operation: Galois/Counter Mode
/// (GCM) and GMAC." The GCM specification states that `tLen` may only have the values {128, 120, 112, 104, 96}, or {64,
/// 32} for certain applications. Other values can be specified for this class, but not all CSP implementations will
/// support them.
class GCMParameterSpec : AlgorithmParameterSpec
{
    private byte[] iv;
    private int tLen;

    /// Constructs a GCMParameterSpec using the specified authentication tag bit-length and IV buffer.
    this(int tLen, byte[] src)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#<init>(int,byte[])
        if (src is null)
            throw new IllegalArgumentException("src array is null");
        init(tLen, src, 0, cast(int) src.length);
        // port:end-body
    }

    /// Constructs a GCMParameterSpec object using the specified authentication tag bit-length and a subset of the
    /// specified buffer as the IV.
    this(int tLen, byte[] src, int offset, int len)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#<init>(int,byte[],int,int)
        init(tLen, src, offset, len);
        // port:end-body
    }

    private void init(int tLen, byte[] src, int offset, int len)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#init(int,byte[],int,int)
        if (tLen < 0)
            throw new IllegalArgumentException("Length argument is negative");
        this.tLen = tLen;
        if (src is null || len < 0 || offset < 0 || len > cast(long) src.length - offset)
            throw new IllegalArgumentException("Invalid buffer arguments");
        iv = src[offset .. offset + len].dup;
        // port:end-body
    }

    /// Returns the authentication tag length.
    int getTLen() const pure nothrow @nogc
    {
        return this.tLen;
    }

    /// Returns the Initialization Vector (IV).
    byte[] getIV()
    {
        // port:body javax.crypto.spec.GCMParameterSpec#getIV()
        return iv.dup;
        // port:end-body
    }
}

@("port:oracle javax.crypto.spec.GCMParameterSpec#<init>(int,byte[])")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 12 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 15 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec((-1), cast(byte[])[
        1
    ]))));
    {
        auto made = new GCMParameterSpec(2, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 2);
    }
    {
        auto made = new GCMParameterSpec(3, cast(byte[])[127, -128]);
        assert(made.getTLen() == 3);
    }
    {
        auto made = new GCMParameterSpec(31, cast(byte[])[1]);
        assert(made.getTLen() == 31);
    }
    {
        auto made = new GCMParameterSpec(32, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 32);
    }
    {
        auto made = new GCMParameterSpec(63, cast(byte[])[127, -128]);
        assert(made.getTLen() == 63);
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec((-100), cast(byte[])[
        1
    ]))));
    {
        auto made = new GCMParameterSpec(255, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 255);
    }
    {
        auto made = new GCMParameterSpec(256, cast(byte[])[127, -128]);
        assert(made.getTLen() == 256);
    }
    {
        auto made = new GCMParameterSpec(65_536, cast(byte[])[1]);
        assert(made.getTLen() == 65_536);
    }
    {
        auto made = new GCMParameterSpec(2_147_483_647, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 2_147_483_647);
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(int.min, cast(byte[])[
        127, -128
    ]))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec((-2_147_483_647), cast(byte[])[
    ]))));
    {
        auto made = new GCMParameterSpec(305_419_896, cast(byte[])[1]);
        assert(made.getTLen() == 305_419_896);
    }
    {
        auto thrown = collectException(new GCMParameterSpec((-305_419_896), cast(byte[])[0, 1, -1]));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec((-305_419_896), cast(byte[])[127, -128]));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(int.min, cast(byte[])[
        1
    ]))));
    {
        auto made = new GCMParameterSpec(2_147_483_647, cast(byte[])[127, -128]);
        assert(made.getTLen() == 2_147_483_647);
    }
    {
        auto made = new GCMParameterSpec(0, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 0);
    }
    {
        auto made = new GCMParameterSpec(7, cast(byte[])[1]);
        assert(made.getTLen() == 7);
    }
    {
        auto made = new GCMParameterSpec(2_147_483_646, cast(byte[])[1]);
        assert(made.getTLen() == 2_147_483_646);
    }
    {
        auto made = new GCMParameterSpec(63, cast(byte[])[1]);
        assert(made.getTLen() == 63);
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec((-1), cast(byte[])[
        0, 1, -1
    ]))));
    {
        auto made = new GCMParameterSpec(10, cast(byte[])[127, -128]);
        assert(made.getTLen() == 10);
    }
    {
        auto made = new GCMParameterSpec(65_535, cast(byte[])[127, -128]);
        assert(made.getTLen() == 65_535);
    }
    {
        auto made = new GCMParameterSpec(2_147_483_646, cast(byte[])[127, -128]);
        assert(made.getTLen() == 2_147_483_646);
    }
    {
        auto made = new GCMParameterSpec(32, cast(byte[])[0, 1, -1]);
        assert(made.getTLen() == 32);
    }
}

@("port:oracle javax.crypto.spec.GCMParameterSpec#<init>(int,byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 23 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(1, cast(byte[])[], 1, 1))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec((-1), cast(byte[])[
        1
    ], (-1), (-1)))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(2, cast(byte[])[
        0, 1, -1
    ], 2, 2))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(3, cast(byte[])[
        127, -128
    ], 3, 3))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(10, cast(byte[])[], 10, 10))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(31, cast(byte[])[1], 31, 31))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(32, cast(byte[])[
        0, 1, -1
    ], 32, 32))));
    {
        auto thrown = collectException(new GCMParameterSpec(63, cast(byte[])[127, -128], 63, 63));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(100, cast(byte[])[], 100, 100))));
    {
        auto thrown = collectException(new GCMParameterSpec((-100), cast(byte[])[1], (-100), (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(255, cast(byte[])[0, 1, -1], 255, 255));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(256, cast(byte[])[127, -128], 256, 256));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(65_535, cast(byte[])[], 65_535, 65_535));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(65_536, cast(byte[])[1], 65_536, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(2_147_483_647, cast(byte[])[0, 1, -1],
                2_147_483_647, 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(int.min, cast(byte[])[127, -128], int.min, int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec((-2_147_483_647), cast(byte[])[],
                (-2_147_483_647), (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(305_419_896, cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec((-305_419_896), cast(byte[])[0, 1,
                -1], (-305_419_896), (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(10, cast(byte[])[0, 1, -1], 2_147_483_647, (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(2_147_483_646, cast(byte[])[], (-2_147_483_647), 256));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(65_536, cast(byte[])[
        1
    ], 1, 100))));
    {
        auto thrown = collectException(new GCMParameterSpec(305_419_896, cast(byte[])[], 10, 64));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(2_147_483_647, cast(byte[])[0, 1, -1],
                64, (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(32, cast(byte[])[], 7, 0))));
    {
        auto thrown = collectException(new GCMParameterSpec(65_536, cast(byte[])[127, -128], (-1), 100));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(65_536, cast(byte[])[], 256, (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec((-1), cast(byte[])[127, -128], 100, int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(255, cast(byte[])[127, -128], 31, 1000));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(65_536, cast(byte[])[
        1
    ], 3, 32))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(65_536, cast(byte[])[
    ], 3, int.min))));
    assert(threw!IllegalArgumentException(collectException(new GCMParameterSpec(65_535, cast(byte[])[
    ], 100, 7))));
    {
        auto made = new GCMParameterSpec(0, cast(byte[])[0, 1, -1], 0, 1);
        assert(made.getTLen() == 0);
    }
    {
        auto thrown = collectException(new GCMParameterSpec(2_147_483_646, cast(byte[])[127, -128],
                2_147_483_646, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(305_419_896, cast(byte[])[127, -128],
                (-2_147_483_647), 2_147_483_646));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new GCMParameterSpec(256, cast(byte[])[0, 1, -1], 64, 255));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.crypto.spec.GCMParameterSpec#getIV()")
unittest
{
    assert(new GCMParameterSpec(100, cast(byte[])[127, -128], 0, 0).getIV().length == 0);
}
// port:end
