// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `KeyPairGenerator` implementations over the pinned OpenSSL: RSA and RSASSA-PSS, EC on the NIST curves
Temurin's SunEC supports (P-256, P-384, P-521), EdDSA (Ed25519, Ed448) and XDH (X25519, X448), with Temurin's
defaults (RSA 3072, EC P-384, Ed25519, X25519), key-size checks and messages.

OpenSSL generates the keys from its own DRBG; a `SecureRandom` passed to `initialize` is accepted and not used.
+/
module flint.java.security.internal.keypairgenerators;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.ffi.crypto : CryptoStatus, NativeKey;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.internal.keys : privateKeyOf, publicKeyOf;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidparameterexception : InvalidParameterException;
import flint.java.security.keypair : KeyPair;
import flint.java.security.keypairgeneratorspi : KeyPairGeneratorSpi;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

/// The `KeyPairGeneratorSpi` of a `Kind.rsa`, `rsaPss`, `ec`, `edDsa` or `xdh` table row.
final class EngineKeyPairGeneratorSpi : KeyPairGeneratorSpi
{
    private immutable(Algorithm)* entry;
    private string type; // the OpenSSL key type
    private uint bits; // RSA
    private string group; // EC

    this(immutable(Algorithm)* entry)
    {
        this.entry = entry;
        final switch (entry.kind) with (Kind)
        {
        case rsa:
        case rsaPss:
            type = entry.nativeName;
            bits = entry.defaultKeySize;
            break;
        case ec:
            type = "EC";
            group = curveOfSize(entry.defaultKeySize);
            break;
        case edDsa:
            type = entry.nativeName.length ? entry.nativeName : "ED25519";
            break;
        case xdh:
            type = entry.nativeName.length ? entry.nativeName : "X25519";
            break;
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305, rsaCipher,
                rsaSignature, rsaPssSignature, ecdsa, ecdsaP1363, edDsaSignature, ecdh,
        xdhAgreement:
                assert(0, "not a key pair generator");
        }
    }

    override void initialize(int keysize, SecureRandom random)
    {
        final switch (entry.kind) with (Kind)
        {
        case rsa:
        case rsaPss:
            checkRsaSize(keysize, (string message) => new InvalidParameterException(message));
            bits = keysize;
            break;
        case ec:
            if (keysize < 112)
                throw new InvalidParameterException("Key size must be at least 112 bits");
            if (keysize > 571)
                throw new InvalidParameterException("Key size must be at most 571 bits");
            group = curveOfSize(keysize);
            if (group is null)
                throw new InvalidParameterException(
                        "No EC parameters available for key size " ~ decimal(keysize) ~ " bits");
            break;
        case edDsa:
            selectNamed(keysize == 255 ? "ED25519" : keysize == 448 ? "ED448" : null, keysize, true);
            break;
        case xdh:
            selectNamed(keysize == 255 ? "X25519" : keysize == 448 ? "X448" : null, keysize, true);
            break;
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305, rsaCipher,
                rsaSignature, rsaPssSignature, ecdsa, ecdsaP1363, edDsaSignature, ecdh,
        xdhAgreement:
                assert(0, "not a key pair generator");
        }
    }

    override void initialize(AlgorithmParameterSpec params, SecureRandom random)
    {
        import flint.java.security.spec.ecgenparameterspec : ECGenParameterSpec;
        import flint.java.security.spec.namedparameterspec : NamedParameterSpec;
        import flint.java.security.spec.rsakeygenparameterspec : RSAKeyGenParameterSpec;

        final switch (entry.kind) with (Kind)
        {
        case rsa:
        case rsaPss:
            auto spec = cast(RSAKeyGenParameterSpec) params;
            if (spec is null)
                throw new InvalidAlgorithmParameterException("Params must be instance of RSAKeyGenParameterSpec");
            auto exponent = spec.getPublicExponent();
            if (exponent !is null && !isF4(exponent))
                throw new InvalidAlgorithmParameterException("Public exponents other than 65537 are not supported");
            if (spec.getKeyParams() !is null)
                throw new InvalidAlgorithmParameterException("Invalid key parameters");
            checkRsaSize(spec.getKeysize(),
                    (string message) => new InvalidAlgorithmParameterException("Invalid key sizes",
                        new InvalidParameterException(message)));
            bits = spec.getKeysize();
            break;
        case ec:
            auto named = cast(ECGenParameterSpec) params;
            if (named is null)
                throw new InvalidAlgorithmParameterException("ECParameterSpec or ECGenParameterSpec required for EC");
            auto curve = curveNamed(named.getName());
            if (curve is null)
                throw new InvalidAlgorithmParameterException("Unknown curve name: " ~ named.getName());
            group = curve;
            break;
        case edDsa:
        case xdh:
            auto named = cast(NamedParameterSpec) params;
            if (named is null)
                throw new InvalidAlgorithmParameterException("Only NamedParameterSpec is supported.");
            const name = named.getName();
            const selected = entry.kind == edDsa ? (equalsIgnoreCase(name, "Ed25519")
                    ? "ED25519" : equalsIgnoreCase(name, "Ed448") ? "ED448" : null) : (equalsIgnoreCase(name,
                    "X25519") ? "X25519" : equalsIgnoreCase(name, "X448") ? "X448" : null);
            if (selected is null)
                throw new InvalidAlgorithmParameterException("Unsupported name: " ~ name);
            try
                selectNamed(selected, 0, false);
            catch (InvalidParameterException e)
                throw new InvalidAlgorithmParameterException(e);
            break;
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305, rsaCipher,
                rsaSignature, rsaPssSignature, ecdsa, ecdsaP1363, edDsaSignature, ecdh,
        xdhAgreement:
                assert(0, "not a key pair generator");
        }
    }

    override KeyPair generateKeyPair()
    {
        NativeKey key;
        const status = key.generate(type, bits, group);
        if (status != CryptoStatus.ok)
            throw new ProviderException("OpenSSL key pair generation failed");
        auto publicKey = publicKeyOf(key);
        auto privateKey = privateKeyOf(key);
        if (publicKey is null || privateKey is null)
            throw new ProviderException("OpenSSL key pair encoding failed");
        return new KeyPair(publicKey, privateKey);
    }

    // EdDSA and XDH: a generator for one curve ("Ed25519") keeps it; the family ("EdDSA") switches.
    private void selectNamed(string selected, int keysize, bool bySize)
    {
        if (selected is null)
            throw new InvalidParameterException("Unsupported size: " ~ decimal(keysize));
        if (entry.nativeName.length != 0 && entry.nativeName != selected)
            throw new InvalidParameterException("Parameters must be " ~ entry.name);
        type = selected;
    }
}

// RSAKeyFactory.checkKeyLengths(keysize, F4, 512, 64 * 1024), with each caller's exception.
private void checkRsaSize(int keysize, Exception delegate(string) @safe fail)
{
    if (keysize < 512)
        throw fail("RSA keys must be at least 512 bits long");
    if (keysize > 16_384)
        throw fail("RSA keys must be no longer than 16384 bits");
}

// The SunEC curve with a field of `bits`: secp256r1, secp384r1 or secp521r1.
private string curveOfSize(int bits) pure nothrow @nogc
{
    switch (bits)
    {
    case 256:
        return "P-256";
    case 384:
        return "P-384";
    case 521:
        return "P-521";
    default:
        return null;
    }
}

// The curves SunEC's ECGenParameterSpec accepts, by standard name, NIST name, X9.62 name and OID.
private string curveNamed(scope const(char)[] name) pure nothrow @nogc
{
    static immutable string[2][] names = [
        ["secp256r1", "P-256"], ["NIST P-256", "P-256"], ["X9.62 prime256v1", "P-256"],
        ["1.2.840.10045.3.1.7", "P-256"], ["secp384r1", "P-384"], ["NIST P-384", "P-384"],
        ["1.3.132.0.34", "P-384"], ["secp521r1", "P-521"], ["NIST P-521", "P-521"],
        ["1.3.132.0.35", "P-521"],
    ];
    foreach (entry; names)
        if (equalsIgnoreCase(entry[0], name))
            return entry[1];
    return null;
}

private bool equalsIgnoreCase(scope const(char)[] left, scope const(char)[] right) pure nothrow @nogc
{
    if (left.length != right.length)
        return false;
    foreach (index, ch; left)
    {
        const a = ch >= 'A' && ch <= 'Z' ? ch + 32 : ch;
        const b = right[index] >= 'A' && right[index] <= 'Z' ? right[index] + 32 : right[index];
        if (a != b)
            return false;
    }
    return true;
}

private bool isF4(BigInteger exponent)
{
    return exponent.equals(BigInteger.valueOf(65_537));
}

private string decimal(int value) pure nothrow
{
    import flint.java.lang.integer : Integer;

    return Integer.toString(value);
}

@("KeyPairGenerator SPI: Temurin's defaults and key types")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;

    version (FlintNativeOpenssl)
    {
        auto ec = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "EC")).generateKeyPair();
        assert(ec.getPublic().getAlgorithm() == "EC" && ec.getPublic().getFormat() == "X.509");
        assert(ec.getPrivate().getAlgorithm() == "EC" && ec.getPrivate().getFormat() == "PKCS#8");
        // A P-384 SubjectPublicKeyInfo is 120 bytes.
        assert(ec.getPublic().getEncoded().length == 120);
        auto ed = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "Ed25519")).generateKeyPair();
        assert(ed.getPublic().getAlgorithm() == "EdDSA" && ed.getPublic().getEncoded().length == 44);
        auto x = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "XDH"));
        x.initialize(448, null);
        assert(x.generateKeyPair().getPublic().getEncoded().length == 68);
        auto rsa = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "RSA"));
        rsa.initialize(1024, null);
        assert(rsa.generateKeyPair().getPublic().getAlgorithm() == "RSA");
    }
}

@("KeyPairGenerator SPI: Java's key-size messages")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;
    import std.exception : collectException;

    auto rsa = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "RSA"));
    assert(collectException!InvalidParameterException(rsa.initialize(256, null))
            .msg == "RSA keys must be at least 512 bits long");
    auto ec = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "EC"));
    assert(collectException!InvalidParameterException(ec.initialize(100, null))
            .msg == "Key size must be at least 112 bits");
    assert(collectException!InvalidParameterException(ec.initialize(224, null))
            .msg == "No EC parameters available for key size 224 bits");
    auto ed = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "Ed25519"));
    assert(collectException!InvalidParameterException(ed.initialize(448, null)).msg == "Parameters must be Ed25519");
    assert(collectException!InvalidParameterException(ed.initialize(300, null)).msg == "Unsupported size: 300");
}
