// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module messagedigest_byte_array_test;

import flint.java.security.digestexception : DigestException;
import flint.java.security.messagedigest : MessageDigest;

version (FlintNativeOpenssl)
{
@safe:
    private immutable byte[6] payload = ['a', 'b', 'c', 'd', 'e', 'f'];
    private immutable ubyte[16] abcMD5 = [
        0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0, 0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72,
    ];
    private immutable ubyte[16] emptyMD5 = [
        0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04, 0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e,
    ];

    @("MessageDigest streams byte arrays and resets after a digest")
    unittest
    {
        auto digest = MessageDigest.getInstance("md5");
        assert(digest.getAlgorithm() == "md5");
        assert(digest.getDigestLength() == 16);
        digest.update(payload[0]);
        digest.update(payload[], 1, 2);
        assert(cast(const(ubyte)[]) digest.digest() == abcMD5[]);
        assert(cast(const(ubyte)[]) digest.digest() == emptyMD5[]);
        digest.update(payload[]);
        digest.reset();
        assert(cast(const(ubyte)[]) digest.digest() == emptyMD5[]);
    }

    @("MessageDigest treats null byte arrays as empty under R26")
    unittest
    {
        auto digest = MessageDigest.getInstance("MD5");
        digest.update(cast(const(byte)[]) null);
        digest.update(cast(const(byte)[]) null, 0, 0);
        digest.update(payload[], 0, 3);
        assert(cast(const(ubyte)[]) digest.digest(cast(const(byte)[]) null) == abcMD5[]);
        assert(cast(const(ubyte)[]) digest.digest(cast(const(byte)[]) null) == emptyMD5[]);
    }

    @("MessageDigest preserves the pending digest when output is too short")
    unittest
    {
        auto digest = MessageDigest.getInstance("MD5");
        digest.update(payload[], 0, 3);
        byte[24] output;
        output[] = 0x55;
        const byte[24] before = output;
        try
        {
            digest.digest(output[], 4, 15);
            assert(false, "a 15-byte destination cannot hold a 16-byte MD5 digest");
        }
        catch (DigestException expected)
        {
            assert(output[] == before[]);
        }
        assert(digest.digest(output[], 4, 20) == 16);
        assert(cast(const(ubyte)[]) output[4 .. 20] == abcMD5[]);
        assert(output[0 .. 4] == before[0 .. 4]);
        assert(output[20 .. 24] == before[20 .. 24]);
        assert(cast(const(ubyte)[]) digest.digest() == emptyMD5[]);
    }
}
