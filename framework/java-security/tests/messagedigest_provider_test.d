// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module messagedigest_provider_test;

import flint.java.security : MessageDigest, NoSuchAlgorithmException;
import std.exception : assertThrown;

@safe:

version (FlintNativeOpenssl)
{
    @("A linked provider supplies the supported MessageDigest algorithms")
    unittest
    {
        assert(MessageDigest.getInstance("SHA-256").getDigestLength() == 32);
    }
}
else
{
    @("MessageDigest reports provider unavailability without the pinned archive")
    unittest
    {
        assertThrown!NoSuchAlgorithmException(MessageDigest.getInstance("MD5"));
    }
}
