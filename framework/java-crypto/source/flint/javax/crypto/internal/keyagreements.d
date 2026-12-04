// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The engine's `KeyAgreement` implementations over the pinned OpenSSL: ECDH and XDH (X25519, X448), two-party, with
/// the state rules and messages of Temurin's `ECDHKeyAgreement` and `XDHKeyAgreement`.
module flint.javax.crypto.internal.keyagreements;

import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, PkeyType;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.internal.keys : loadPrivate, loadPublic;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.keyagreementspi : KeyAgreementSpi;
import flint.javax.crypto.secretkey : SecretKey;
import flint.javax.crypto.shortbufferexception : ShortBufferException;
import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

@safe:

/// The `KeyAgreementSpi` of a `Kind.ecdh` or `Kind.xdhAgreement` table row.
final class EngineKeyAgreementSpi : KeyAgreementSpi
{
    private immutable(Algorithm)* entry;
    private PrivateKey privateKey;
    private PublicKey publicKey;

    this(immutable(Algorithm)* entry) pure nothrow @nogc
    {
        this.entry = entry;
    }

    protected override void engineInit(Key key, SecureRandom random)
    {
        auto candidate = cast(PrivateKey) key;
        if (candidate is null)
            throw new InvalidKeyException("Key must be instance of PrivateKey");
        NativeKey native;
        if (!loadPrivate(candidate, native) || !accepts(native.type()))
            throw new InvalidKeyException("Unsupported key type: " ~ key.getAlgorithm());
        privateKey = candidate;
        publicKey = null;
    }

    protected override void engineInit(Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        if (params !is null)
            throw new InvalidAlgorithmParameterException("Parameters not supported");
        engineInit(key, random);
    }

    protected override Key engineDoPhase(Key key, bool lastPhase)
    {
        if (privateKey is null)
            throw new IllegalStateException("Not initialized");
        if (publicKey !is null)
            throw new IllegalStateException("Phase already executed");
        if (!lastPhase)
            throw new IllegalStateException("Only two party agreement supported, lastPhase must be true");
        auto candidate = cast(PublicKey) key;
        NativeKey native;
        if (candidate is null || !loadPublic(candidate, native) || !accepts(native.type()))
            throw new InvalidKeyException(entry.kind == Kind.ecdh
                    ? "Key must be a PublicKey with algorithm EC" : "Unsupported key type");
        publicKey = candidate;
        return null;
    }

    protected override byte[] engineGenerateSecret()
    {
        if (privateKey is null || publicKey is null)
            throw new IllegalStateException("Not initialized correctly");
        NativeKey mine;
        NativeKey peer;
        if (!loadPrivate(privateKey, mine) || !loadPublic(publicKey, peer))
            throw new IllegalStateException("Not initialized correctly");
        size_t length;
        if (mine.derive(peer, null, length) != CryptoStatus.ok)
            throw new IllegalStateException(new InvalidKeyException("Keys are on different curves"));
        auto secret = new byte[length];
        if (mine.derive(peer, cast(ubyte[]) secret, length) != CryptoStatus.ok)
            throw new IllegalStateException(new InvalidKeyException("Key agreement failed"));
        publicKey = null; // the agreement is ready for another doPhase
        return secret[0 .. length];
    }

    protected override int engineGenerateSecret(byte[] sharedSecret, int offset)
    {
        import flint.java.lang.integer : Integer;

        if (privateKey is null || publicKey is null)
            throw new IllegalStateException("Not initialized correctly");
        NativeKey mine;
        NativeKey peer;
        size_t length;
        if (!loadPrivate(privateKey, mine) || !loadPublic(publicKey, peer) || mine.derive(peer,
                null, length) != CryptoStatus.ok)
            throw new IllegalStateException("Not initialized correctly");
        if (cast(long) length > cast(long) sharedSecret.length - offset)
            throw new ShortBufferException("Need " ~ Integer.toString(cast(
                    int) length) ~ " bytes, only " ~ Integer.toString(
                    cast(int)(sharedSecret.length - offset)) ~ " available");
        auto secret = engineGenerateSecret();
        sharedSecret[offset .. offset + secret.length] = secret[];
        secret[] = 0;
        return cast(int) length;
    }

    protected override SecretKey engineGenerateSecret(string algorithm)
    {
        if (algorithm is null)
            throw new NoSuchAlgorithmException("Algorithm must not be null");
        if (!isSupportedKeyAgreementOutputAlgorithm(algorithm))
            throw new NoSuchAlgorithmException("Unsupported secret key algorithm: " ~ algorithm);
        auto secret = engineGenerateSecret();
        scope (exit)
            secret[] = 0;
        return new SecretKeySpec(secret, algorithm);
    }

    private bool accepts(PkeyType type) const pure nothrow @nogc
    {
        if (entry.kind == Kind.ecdh)
            return type == PkeyType.ec;
        return entry.nativeName == "X25519" ? type == PkeyType.x25519 : entry.nativeName == "X448"
            ? type == PkeyType.x448 : type == PkeyType.x25519 || type == PkeyType.x448;
    }
}

/// `KeyUtil.isSupportedKeyAgreementOutputAlgorithm(algorithm)`: "TlsPremasterSecret" or "Generic", ignoring case.
bool isSupportedKeyAgreementOutputAlgorithm(scope const(char)[] algorithm) pure nothrow @nogc
{
    return equalsIgnoreCase(algorithm, "TlsPremasterSecret") || equalsIgnoreCase(algorithm, "Generic");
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
