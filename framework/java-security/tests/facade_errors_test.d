// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module facade_errors_test;

import flint.java.lang : IllegalArgumentException, IndexOutOfBoundsException;
import flint.java.security : DigestException, MessageDigest, NoSuchAlgorithmException;
import std.exception : assertThrown;

version (FlintNativeOpenssl)
{
@safe:
    @("MessageDigest treats null and empty algorithm names alike")
    unittest
    {
        assertThrown!NoSuchAlgorithmException(MessageDigest.getInstance("SHA512-224"));
        assertThrown!NoSuchAlgorithmException(MessageDigest.getInstance(""));
        assertThrown!NoSuchAlgorithmException(MessageDigest.getInstance(null));
    }

    @("MessageDigest checks array bounds before handing the provider a buffer")
    unittest
    {
        auto digest = MessageDigest.getInstance("SHA-256");
        byte[4] input = ['a', 'b', 'c', 'd'];
        byte[32] output;
        assertThrown!IllegalArgumentException(digest.update(input[], 2, 3));
        assertThrown!IllegalArgumentException(digest.update(input[], int.min, 1));
        assertThrown!IllegalArgumentException(digest.digest(output[], int.min, 1));
        assertThrown!IndexOutOfBoundsException(digest.update(input[], -1, 2));
        assertThrown!IndexOutOfBoundsException(digest.update(input[], 0, -1));
        assertThrown!IllegalArgumentException(digest.digest(output[], 1, 32));
        assertThrown!DigestException(digest.digest(output[], -1, 32));
        assert(digest.digest(output[], 0, 32) == 32);
    }

    @("Destroying a MessageDigest releases its native owner")
    @system unittest
    {
        auto digest = MessageDigest.getInstance("MD5");
        assert(digest.getDigestLength() == 16);
        destroy(digest);
    }
}
