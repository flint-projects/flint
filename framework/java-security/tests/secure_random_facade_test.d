// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module secure_random_facade_test;

import flint.java.lang : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.securerandom : SecureRandom;
import std.exception : assertThrown;

@safe:

@("SecureRandom rejects unknown Java algorithms and negative seed lengths")
unittest
{
    assertThrown!NoSuchAlgorithmException(SecureRandom.getInstance("CTR-DRBG"));
    assertThrown!NoSuchAlgorithmException(SecureRandom.getInstance(""));
    assertThrown!NoSuchAlgorithmException(SecureRandom.getInstance(null));
    try
    {
        SecureRandom.getSeed(-1);
        assert(0, "negative seed length accepted");
    }
    catch (IllegalArgumentException failure)
    {
        assert(failure.getMessage() == "numBytes cannot be negative");
    }
    assert(SecureRandom.getSeed(0).length == 0);
}

version (FlintNativeOpenssl)
{
    @("SecureRandom preserves Java default, subtype and factory names")
    unittest
    {
        class Subclass : SecureRandom
        {
        }

        assert(new SecureRandom().getAlgorithm() == "NativePRNG");
        assert(new SecureRandom(cast(const(byte)[]) null).getAlgorithm() == "NativePRNG");
        assert(new Subclass().getAlgorithm() == "unknown");
        assert(SecureRandom.getInstance("DRBG").getAlgorithm() == "DRBG");
        assert(SecureRandom.getInstance("drbg").getAlgorithm() == "drbg");
        assert(SecureRandom.getInstance("NativePRNG").getAlgorithm() == "NativePRNG");
        assert(SecureRandom.getInstance("nativeprng").getAlgorithm() == "nativeprng");
    }

    @("Explicit destruction closes the SecureRandom native owner")
    @system unittest
    {
        auto random = new SecureRandom();
        destroy(random);
    }

    @("SecureRandom seed operations and generation honor slice bounds")
    unittest
    {
        auto random = new SecureRandom([cast(byte) 1, 2, 3]);
        byte[132] storage;
        storage[] = 0x55;
        random.setSeed(0L);
        random.setSeed(-2L);
        random.setSeed(cast(const(byte)[]) null);
        random.nextBytes(null);
        random.nextBytes(storage[1 .. $ - 1]);
        assert(storage[0] == 0x55 && storage[$ - 1] == 0x55);
        assert(random.generateSeed(129).length == 129);
        assert(SecureRandom.getSeed(1).length == 1);
        assert(random.generateSeed(0).length == 0);
    }
}
else
{
    @("SecureRandom reports unavailable provider for nonempty operations")
    unittest
    {
        assertThrown!ProviderException(new SecureRandom());
        assertThrown!NoSuchAlgorithmException(SecureRandom.getInstance("DRBG"));
        assertThrown!ProviderException(SecureRandom.getSeed(1));
    }
}
