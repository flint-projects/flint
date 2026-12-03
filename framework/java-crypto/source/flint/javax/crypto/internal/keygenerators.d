// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The engine's `KeyGenerator` implementations: random secret keys for AES, ChaCha20 and the HMACs, with the key
/// sizes, defaults and messages of Temurin's SunJCE generators. The randomness is the caller's `SecureRandom`, or the
/// pinned OpenSSL's DRBG when there is none.
module flint.javax.crypto.internal.keygenerators;

import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidparameterexception : InvalidParameterException;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.keygeneratorspi : KeyGeneratorSpi;
import flint.javax.crypto.secretkey : SecretKey;
import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

@safe:

/// The `KeyGeneratorSpi` of a `Kind.secretKey` table row.
final class EngineKeyGeneratorSpi : KeyGeneratorSpi
{
    private immutable(Algorithm)* entry;
    private int keySize; // bits
    private SecureRandom random;

    this(immutable(Algorithm)* entry) pure nothrow @nogc
    in (entry.kind == Kind.secretKey)
    {
        this.entry = entry;
        this.keySize = entry.defaultKeySize;
    }

    protected override void engineInit(SecureRandom random)
    {
        if (entry.name != "AES")
            keySize = entry.defaultKeySize; // KeyGeneratorCore.implInit resets the size; AES keeps it
        this.random = random;
    }

    protected override void engineInit(AlgorithmParameterSpec params, SecureRandom random)
    {
        throw new InvalidAlgorithmParameterException(entry.name ~ " key generation does not take any parameters");
    }

    protected override void engineInit(int keysize, SecureRandom random)
    {
        if (entry.name == "AES")
        {
            if (keysize % 8 != 0 || (keysize != 128 && keysize != 192 && keysize != 256))
                throw new InvalidParameterException("Wrong keysize: must be equal to 128, 192 or 256");
        }
        else if (entry.name == "ChaCha20")
        {
            if (keysize != 256)
                throw new InvalidParameterException("Key length for ChaCha20 must be 256 bits");
        }
        else if (keysize < 40)
            throw new InvalidParameterException("Key length must be at least 40 bits");
        this.keySize = keysize;
        this.random = random;
    }

    protected override SecretKey engineGenerateKey()
    {
        if (random is null)
            random = new SecureRandom();
        auto bytes = new byte[(keySize + 7) >> 3];
        scope (exit)
            bytes[] = 0;
        random.nextBytes(bytes);
        return new SecretKeySpec(bytes, entry.name);
    }
}

@("KeyGenerator SPI: Temurin's default sizes and key-size checks")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;
    import std.exception : collectException;

    auto aes = new EngineKeyGeneratorSpi(lookup(ServiceType.keyGenerator, "AES"));
    version (FlintNativeOpenssl)
    {
        auto key = aes.engineGenerateKey();
        assert(key.getAlgorithm() == "AES" && key.getFormat() == "RAW" && key.getEncoded().length == 32);
        aes.engineInit(128, null);
        assert(aes.engineGenerateKey().getEncoded().length == 16);
        auto hmac = new EngineKeyGeneratorSpi(lookup(ServiceType.keyGenerator, "HmacSHA384"));
        assert(hmac.engineGenerateKey().getEncoded().length == 48);
        hmac.engineInit(41, null);
        assert(hmac.engineGenerateKey().getEncoded().length == 6);
    }
    assert(collectException!InvalidParameterException(aes.engineInit(64, null))
            .msg == "Wrong keysize: must be equal to 128, 192 or 256");
    assert(collectException!InvalidAlgorithmParameterException(aes.engineInit(cast(AlgorithmParameterSpec) null,
            null)).msg == "AES key generation does not take any parameters");
    auto chacha = new EngineKeyGeneratorSpi(lookup(ServiceType.keyGenerator, "ChaCha20"));
    assert(collectException!InvalidParameterException(chacha.engineInit(128, null))
            .msg == "Key length for ChaCha20 must be 256 bits");
    auto hmac1 = new EngineKeyGeneratorSpi(lookup(ServiceType.keyGenerator, "HmacSHA1"));
    assert(collectException!InvalidParameterException(hmac1.engineInit(39, null))
            .msg == "Key length must be at least 40 bits");
}
