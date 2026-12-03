// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's asymmetric keys: a public key is its X.509 SubjectPublicKeyInfo and a private key its PKCS#8
PrivateKeyInfo, both DER, as OpenSSL encodes them. Operations decode a key into a `NativeKey` for their duration.

Keys from another provider work when they expose one of these encodings (`getFormat()` "X.509" or "PKCS#8").
+/
module flint.java.security.internal.keys;

import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, PkeyType;
import flint.java.security.key : Key;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;

@safe:

/// A public key of the engine: its algorithm and X.509 encoding.
final class EnginePublicKey : PublicKey
{
    private string algorithm;
    private immutable(byte)[] encoded;

    package(flint) this(string algorithm, immutable(byte)[] encoded) pure nothrow @nogc
    {
        this.algorithm = algorithm;
        this.encoded = encoded;
    }

    string getAlgorithm() const pure nothrow @nogc
    {
        return algorithm;
    }

    string getFormat() const pure nothrow @nogc
    {
        return "X.509";
    }

    byte[] getEncoded() const pure nothrow
    {
        return encoded.dup;
    }

    /// Keys are equal when their algorithms and encodings are.
    override bool opEquals(Object other) const
    {
        auto that = cast(const EnginePublicKey) other;
        return that !is null && that.encoded == encoded;
    }

    /// Java's `Arrays.hashCode` of the encoding.
    override size_t toHash() const nothrow
    {
        return cast(uint) arrayHash(encoded);
    }
}

/// A private key of the engine: its algorithm and PKCS#8 encoding.
final class EnginePrivateKey : PrivateKey
{
    private string algorithm;
    private immutable(byte)[] encoded;

    package(flint) this(string algorithm, immutable(byte)[] encoded) pure nothrow @nogc
    {
        this.algorithm = algorithm;
        this.encoded = encoded;
    }

    string getAlgorithm() const pure nothrow @nogc
    {
        return algorithm;
    }

    string getFormat() const pure nothrow @nogc
    {
        return "PKCS#8";
    }

    byte[] getEncoded() const pure nothrow
    {
        return encoded.dup;
    }

    /// Keys are equal when their encodings are.
    override bool opEquals(Object other) const
    {
        auto that = cast(const EnginePrivateKey) other;
        return that !is null && that.encoded == encoded;
    }

    /// Java's `Arrays.hashCode` of the encoding.
    override size_t toHash() const nothrow
    {
        return cast(uint) arrayHash(encoded);
    }
}

/// The Java algorithm name of an OpenSSL key type, as Temurin's key classes report it.
string javaAlgorithm(PkeyType type) pure nothrow @nogc
{
    final switch (type)
    {
    case PkeyType.rsa:
        return "RSA";
    case PkeyType.rsaPss:
        return "RSASSA-PSS";
    case PkeyType.ec:
        return "EC";
    case PkeyType.ed25519:
    case PkeyType.ed448:
        return "EdDSA";
    case PkeyType.x25519:
    case PkeyType.x448:
        return "XDH";
    case PkeyType.other:
        return null;
    }
}

/// The public half of a native key as an engine key, or null when OpenSSL can't encode it.
EnginePublicKey publicKeyOf(ref const NativeKey key) nothrow
{
    size_t length;
    if (key.publicDer(null, length) != CryptoStatus.ok || length == 0)
        return null;
    auto der = new ubyte[length];
    if (key.publicDer(der, length) != CryptoStatus.ok)
        return null;
    return new EnginePublicKey(javaAlgorithm(key.type()), immutableBytes(der[0 .. length]));
}

/// The private half of a native key as an engine key, or null when OpenSSL can't encode it.
EnginePrivateKey privateKeyOf(ref const NativeKey key) nothrow
{
    size_t length;
    if (key.privateDer(null, length) != CryptoStatus.ok || length == 0)
        return null;
    auto der = new ubyte[length];
    scope (exit)
        der[] = 0;
    if (key.privateDer(der, length) != CryptoStatus.ok)
        return null;
    return new EnginePrivateKey(javaAlgorithm(key.type()), immutableBytes(der[0 .. length]));
}

/// Decodes a public key's X.509 encoding into `native`; false when the key has none or OpenSSL rejects it.
bool loadPublic(Key key, ref NativeKey native)
{
    if (key is null || key.getFormat() != "X.509")
        return false;
    auto der = key.getEncoded();
    return der.length != 0 && native.fromPublic(cast(const(ubyte)[]) der) == CryptoStatus.ok;
}

/// Decodes a private key's PKCS#8 encoding into `native`; false when the key has none or OpenSSL rejects it.
bool loadPrivate(Key key, ref NativeKey native)
{
    if (key is null || key.getFormat() != "PKCS#8")
        return false;
    auto der = key.getEncoded();
    scope (exit)
        der[] = 0;
    return der.length != 0 && native.fromPrivate(cast(const(ubyte)[]) der) == CryptoStatus.ok;
}

private immutable(byte)[] immutableBytes(scope const(ubyte)[] bytes) pure nothrow
{
    return cast(immutable(byte)[]) bytes.idup;
}

private int arrayHash(scope const(byte)[] bytes) pure nothrow @nogc
{
    int hash = 1;
    foreach (value; bytes)
        hash = 31 * hash + value;
    return hash;
}
