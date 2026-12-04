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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/javax/crypto/KeyAgreement.java.
module flint.javax.crypto.keyagreement;

import flint.java.security.internal.algorithms : ServiceType;
import flint.java.security.internal.getinstance : getService, Service;
import flint.java.security.key : Key;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.provider : Provider;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.keyagreementspi : KeyAgreementSpi;
import flint.javax.crypto.secretkey : SecretKey;

@safe:

/++
A key agreement (key exchange) protocol: ECDH and XDH (X25519, X448) with the standard names of Temurin's SunEC,
computed by the pinned OpenSSL. Flint's services come from a build-time table, so there is no provider failover: the
provider is chosen by `getInstance`. A `SecureRandom` passed to `init` is accepted and not used.
+/
class KeyAgreement
{
    private Provider provider;
    private KeyAgreementSpi spi;
    private string algorithm;

    /// Creates a `KeyAgreement` object from a provider implementation.
    protected this(KeyAgreementSpi keyAgreeSpi, Provider provider, string algorithm) pure nothrow @nogc
    {
        this.spi = keyAgreeSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// The algorithm name of this `KeyAgreement` object, as `getInstance` received it.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return algorithm;
    }

    /// A `KeyAgreement` object for the specified algorithm, from the most preferred provider that has it.
    static KeyAgreement getInstance(string algorithm)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        Service service;
        try
            service = getService(ServiceType.keyAgreement, algorithm);
        catch (NoSuchAlgorithmException)
            throw new NoSuchAlgorithmException("Algorithm " ~ algorithm ~ " not available");
        return new KeyAgreement(newSpi(service), service.provider, algorithm);
    }

    /// A `KeyAgreement` object from the named provider.
    static KeyAgreement getInstance(string algorithm, string provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyAgreement, algorithm, provider);
        return new KeyAgreement(newSpi(service), service.provider, algorithm);
    }

    /// A `KeyAgreement` object from the specified provider object.
    static KeyAgreement getInstance(string algorithm, Provider provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyAgreement, algorithm, provider);
        return new KeyAgreement(newSpi(service), service.provider, algorithm);
    }

    /// The provider of this `KeyAgreement` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return provider;
    }

    /// Initializes this key agreement with the given private key.
    final void init(Key key)
    {
        init(key, cast(SecureRandom) null);
    }

    /// Initializes this key agreement with the given private key and source of randomness.
    final void init(Key key, SecureRandom random)
    {
        SpiAccess.initialize(spi, key, random);
    }

    /// Initializes this key agreement with the given private key and algorithm parameters.
    final void init(Key key, AlgorithmParameterSpec params)
    {
        init(key, params, null);
    }

    /// Initializes this key agreement with the given private key, algorithm parameters and source of randomness.
    final void init(Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        SpiAccess.initialize(spi, key, params, random);
    }

    /// Executes the next phase of this key agreement with the given key from another party.
    final Key doPhase(Key key, bool lastPhase)
    {
        return SpiAccess.doPhase(spi, key, lastPhase);
    }

    /// Generates the shared secret.
    final byte[] generateSecret()
    {
        return SpiAccess.generateSecret(spi);
    }

    /// Generates the shared secret into `sharedSecret`, starting at `offset`.
    final int generateSecret(byte[] sharedSecret, int offset)
    {
        return SpiAccess.generateSecret(spi, sharedSecret, offset);
    }

    /// Generates the shared secret as a `SecretKey` of the requested algorithm ("Generic" or "TlsPremasterSecret").
    final SecretKey generateSecret(string algorithm)
    {
        return SpiAccess.generateSecret(spi, algorithm);
    }
}

// KeyAgreementSpi's engine methods are protected, and D's protected has no package access: KeyAgreement reaches
// them through a subclass's static members, as Java's javax.crypto package does.
private abstract class SpiAccess : KeyAgreementSpi
{
    static void initialize(KeyAgreementSpi spi, Key key, SecureRandom random)
    {
        spi.engineInit(key, random);
    }

    static void initialize(KeyAgreementSpi spi, Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        spi.engineInit(key, params, random);
    }

    static Key doPhase(KeyAgreementSpi spi, Key key, bool lastPhase)
    {
        return spi.engineDoPhase(key, lastPhase);
    }

    static byte[] generateSecret(KeyAgreementSpi spi)
    {
        return spi.engineGenerateSecret();
    }

    static int generateSecret(KeyAgreementSpi spi, byte[] sharedSecret, int offset)
    {
        return spi.engineGenerateSecret(sharedSecret, offset);
    }

    static SecretKey generateSecret(KeyAgreementSpi spi, string algorithm)
    {
        return spi.engineGenerateSecret(algorithm);
    }
}

// The engine's KeyAgreementSpi for a table row.
private KeyAgreementSpi newSpi(Service service)
{
    import flint.javax.crypto.internal.keyagreements : EngineKeyAgreementSpi;

    return new EngineKeyAgreementSpi(service.entry);
}

@("KeyAgreement: X25519 and ECDH agree; Java's state messages")
unittest
{
    import flint.java.lang.illegalstateexception : IllegalStateException;
    import flint.java.lang.nullpointerexception : NullPointerException;
    import flint.java.security.keypairgenerator : KeyPairGenerator;
    import std.exception : collectException;

    assert(collectException!NullPointerException(KeyAgreement.getInstance(null)).msg == "null algorithm name");
    assert(collectException!NoSuchAlgorithmException(KeyAgreement.getInstance("DH"))
            .msg == "Algorithm DH not available");
    version (FlintNativeOpenssl)
    {
        foreach (algorithm; ["X25519", "ECDH"])
        {
            auto generator = KeyPairGenerator.getInstance(algorithm == "ECDH" ? "EC" : algorithm);
            auto alice = generator.generateKeyPair();
            auto bob = generator.generateKeyPair();
            auto a = KeyAgreement.getInstance(algorithm);
            assert(a.getProvider().getName() == "SunEC");
            a.init(alice.getPrivate());
            assert(collectException!IllegalStateException(a.generateSecret()).msg == "Not initialized correctly");
            a.doPhase(bob.getPublic(), true);
            auto b = KeyAgreement.getInstance(algorithm, "SunEC");
            b.init(bob.getPrivate());
            b.doPhase(alice.getPublic(), true);
            auto secret = a.generateSecret();
            assert(secret.length == (algorithm == "X25519" ? 32 : 48) && secret == b.generateSecret());
            assert(collectException!IllegalStateException(a.doPhase(bob.getPublic(), false))
                    .msg == "Only two party agreement supported, lastPhase must be true");
        }
    }
}
