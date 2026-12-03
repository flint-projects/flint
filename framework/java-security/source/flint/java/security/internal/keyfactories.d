// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `KeyFactory` implementations over the pinned OpenSSL: keys from their X.509 (`X509EncodedKeySpec`) and
PKCS#8 (`PKCS8EncodedKeySpec`) encodings, for RSA, RSASSA-PSS, EC, EdDSA and XDH.

The algorithm-specific specs (`RSAPublicKeySpec`, `ECPrivateKeySpec`, ...) need the key interfaces with their
`BigInteger` components (`RSAPublicKey`, `ECPublicKey`, ...), which the engine's keys don't implement yet; they are
rejected with Temurin's messages.
+/
module flint.java.security.internal.keyfactories;

import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, PkeyType;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.internal.keys : EnginePrivateKey, EnginePublicKey, loadPrivate,
    loadPublic, privateKeyOf, publicKeyOf;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.keyfactoryspi : KeyFactorySpi;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.publickey : PublicKey;
import flint.java.security.spec.invalidkeyspecexception : InvalidKeySpecException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.spec.pkcs8encodedkeyspec : PKCS8EncodedKeySpec;
import flint.java.security.spec.x509encodedkeyspec : X509EncodedKeySpec;

@safe:

/// The `KeyFactorySpi` of a `Kind.rsa`, `rsaPss`, `ec`, `edDsa` or `xdh` table row.
final class EngineKeyFactorySpi : KeyFactorySpi
{
    private immutable(Algorithm)* entry;

    this(immutable(Algorithm)* entry) pure nothrow @nogc
    {
        this.entry = entry;
    }

    protected override PublicKey engineGeneratePublic(KeySpec keySpec)
    {
        auto spec = cast(X509EncodedKeySpec) keySpec;
        if (spec is null)
            throw new InvalidKeySpecException(onlyEncoded(true));
        NativeKey key;
        if (key.fromPublic(cast(const(ubyte)[]) spec.getEncoded()) != CryptoStatus.ok || !accepts(key.type()))
            throw new InvalidKeySpecException("Inappropriate key specification",
                    new InvalidKeyException("Invalid " ~ entry.name ~ " public key encoding"));
        auto result = publicKeyOf(key);
        if (result is null)
            throw new ProviderException("OpenSSL key encoding failed");
        return result;
    }

    protected override PrivateKey engineGeneratePrivate(KeySpec keySpec)
    {
        auto spec = cast(PKCS8EncodedKeySpec) keySpec;
        if (spec is null)
            throw new InvalidKeySpecException(onlyEncoded(false));
        NativeKey key;
        auto der = spec.getEncoded();
        scope (exit)
            der[] = 0;
        if (key.fromPrivate(cast(const(ubyte)[]) der) != CryptoStatus.ok || !accepts(key.type()))
            throw new InvalidKeySpecException("Inappropriate key specification",
                    new InvalidKeyException("Invalid " ~ entry.name ~ " private key encoding"));
        auto result = privateKeyOf(key);
        if (result is null)
            throw new ProviderException("OpenSSL key encoding failed");
        return result;
    }

    protected override Key engineTranslateKey(Key key)
    {
        if (key is null)
            throw new InvalidKeyException("Key must not be null");
        if (cast(EnginePublicKey) key !is null || cast(EnginePrivateKey) key !is null)
        {
            NativeKey native;
            const isPublic = cast(EnginePublicKey) key !is null;
            if ((isPublic ? loadPublic(key, native) : loadPrivate(key, native)) && accepts(native.type()))
                return key;
            throw new InvalidKeyException("Key must be of type " ~ entry.name);
        }
        NativeKey native;
        if (cast(PublicKey) key !is null && loadPublic(key, native) && accepts(native.type()))
            return publicKeyOf(native);
        if (cast(PrivateKey) key !is null && loadPrivate(key, native) && accepts(native.type()))
            return privateKeyOf(native);
        throw new InvalidKeyException("Unsupported key type or format: " ~ key.getAlgorithm());
    }

    // Whether this factory's algorithm takes keys of an OpenSSL type.
    private bool accepts(PkeyType type) const pure nothrow @nogc
    {
        final switch (entry.kind) with (Kind)
        {
        case rsa:
            return type == PkeyType.rsa;
        case rsaPss:
            return type == PkeyType.rsaPss || type == PkeyType.rsa;
        case ec:
            return type == PkeyType.ec;
        case edDsa:
            return entry.nativeName == "ED25519" ? type == PkeyType.ed25519 : entry.nativeName == "ED448"
                ? type == PkeyType.ed448 : type == PkeyType.ed25519 || type == PkeyType.ed448;
        case xdh:
            return entry.nativeName == "X25519" ? type == PkeyType.x25519 : entry.nativeName == "X448"
                ? type == PkeyType.x448 : type == PkeyType.x25519 || type == PkeyType.x448;
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305, rsaCipher,
                rsaSignature, rsaPssSignature, ecdsa, ecdsaP1363, edDsaSignature, ecdh, xdhAgreement,
                ivParameters, gcmParameters, chacha20Poly1305Parameters:
                return false;
        }
    }

    // Temurin's message for a spec this factory doesn't take.
    private string onlyEncoded(bool isPublic) const pure nothrow
    {
        final switch (entry.kind) with (Kind)
        {
        case rsa:
        case rsaPss:
            return isPublic ? "Only RSAPublicKeySpec and X509EncodedKeySpec supported for RSA public keys"
                : "Only RSAPrivate(Crt)KeySpec and PKCS8EncodedKeySpec supported for RSA private keys";
        case ec:
            return isPublic ? "Only ECPublicKeySpec and X509EncodedKeySpec supported for EC public keys"
                : "Only ECPrivateKeySpec and PKCS8EncodedKeySpec supported for EC private keys";
        case edDsa:
        case xdh:
            return "Unsupported key specification";
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305, rsaCipher,
                rsaSignature, rsaPssSignature, ecdsa, ecdsaP1363, edDsaSignature, ecdh, xdhAgreement, ivParameters,
                gcmParameters, chacha20Poly1305Parameters:
                return "Unsupported key specification";
        }
    }
}

@("KeyFactory SPI: encoded keys round-trip; other specs and key types are rejected")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;
    import flint.java.security.internal.keypairgenerators : EngineKeyPairGeneratorSpi;
    import std.exception : collectException;

    auto ec = new EngineKeyFactorySpi(lookup(ServiceType.keyFactory, "EC"));
    assert(collectException!InvalidKeySpecException(ec.engineGeneratePublic(null))
            .msg == "Only ECPublicKeySpec and X509EncodedKeySpec supported for EC public keys");
    version (FlintNativeOpenssl)
    {
        auto pair = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "EC")).generateKeyPair();
        auto publicKey = ec.engineGeneratePublic(new X509EncodedKeySpec(pair.getPublic().getEncoded()));
        assert(publicKey.getEncoded() == pair.getPublic().getEncoded() && publicKey.getAlgorithm() == "EC");
        auto privateKey = ec.engineGeneratePrivate(new PKCS8EncodedKeySpec(pair.getPrivate().getEncoded()));
        assert(privateKey.getFormat() == "PKCS#8");
        auto rsa = new EngineKeyFactorySpi(lookup(ServiceType.keyFactory, "RSA"));
        assert(collectException!InvalidKeySpecException(
                rsa.engineGeneratePublic(new X509EncodedKeySpec(pair.getPublic().getEncoded()))) !is null);
        assert(collectException!InvalidKeySpecException(ec.engineGeneratePublic(new X509EncodedKeySpec([
            48, 0
        ]))) !is null);
    }
}
