// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's asymmetric keys: a public key is its X.509 SubjectPublicKeyInfo and a private key its PKCS#8
PrivateKeyInfo, both DER, as OpenSSL encodes them. Operations decode a key into a `NativeKey` for their duration.

Keys from another provider work when they expose one of these encodings (`getFormat()` "X.509" or "PKCS#8").
+/
module flint.java.security.internal.keys;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, PkeyType;
import flint.java.security.interfaces.ecprivatekey : ECPrivateKey;
import flint.java.security.interfaces.ecpublickey : ECPublicKey;
import flint.java.security.interfaces.rsaprivatecrtkey : RSAPrivateCrtKey;
import flint.java.security.interfaces.rsapublickey : RSAPublicKey;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.spec.ecpoint : ECPoint;
import flint.java.security.key : Key;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;

@safe:

/// A public key of the engine: its algorithm and X.509 encoding.
class EnginePublicKey : PublicKey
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
class EnginePrivateKey : PrivateKey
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

/// The public half of a native key as an engine key, or null when OpenSSL can't encode it. RSA keys implement
/// `RSAPublicKey` and EC keys `ECPublicKey`, with their components read from OpenSSL.
EnginePublicKey publicKeyOf(ref const NativeKey key)
{
    size_t length;
    if (key.publicDer(null, length) != CryptoStatus.ok || length == 0)
        return null;
    auto der = new ubyte[length];
    if (key.publicDer(der, length) != CryptoStatus.ok)
        return null;
    const type = key.type();
    auto encoded = immutableBytes(der[0 .. length]);
    if (type == PkeyType.rsa || type == PkeyType.rsaPss)
        return new EngineRsaPublicKey(javaAlgorithm(type), encoded, component(key, "n"), component(key, "e"));
    if (type == PkeyType.ec)
        return new EngineEcPublicKey(encoded, new ECPoint(component(key, "qx"), component(key, "qy")));
    return new EnginePublicKey(javaAlgorithm(type), encoded);
}

/// The private half of a native key as an engine key, or null when OpenSSL can't encode it. RSA keys implement
/// `RSAPrivateCrtKey` and EC keys `ECPrivateKey`.
EnginePrivateKey privateKeyOf(ref const NativeKey key)
{
    size_t length;
    if (key.privateDer(null, length) != CryptoStatus.ok || length == 0)
        return null;
    auto der = new ubyte[length];
    scope (exit)
        der[] = 0;
    if (key.privateDer(der, length) != CryptoStatus.ok)
        return null;
    const type = key.type();
    auto encoded = immutableBytes(der[0 .. length]);
    if (type == PkeyType.rsa || type == PkeyType.rsaPss)
        return new EngineRsaPrivateKey(javaAlgorithm(type), encoded, [
        component(key, "n"), component(key, "e"), component(key, "d"), component(key,
                "rsa-factor1"), component(key, "rsa-factor2"), component(key, "rsa-exponent1"),
        component(key, "rsa-exponent2"), component(key, "rsa-coefficient1")
    ]);
    if (type == PkeyType.ec)
        return new EngineEcPrivateKey(encoded, component(key, "priv"));
    return new EnginePrivateKey(javaAlgorithm(type), encoded);
}

// A BIGNUM component of the key as a non-negative BigInteger, or null when the key lacks it.
private BigInteger component(ref const NativeKey key, string name)
{
    size_t length;
    if (key.bnParam(name, null, length) != CryptoStatus.ok)
        return null;
    auto bytes = new ubyte[length];
    scope (exit)
        bytes[] = 0;
    if (length != 0 && key.bnParam(name, bytes, length) != CryptoStatus.ok)
        return null;
    return new BigInteger(1, cast(const(byte)[]) bytes[0 .. length]);
}

/// An RSA (or RSASSA-PSS) public key: `RSAPublicKey`.
final class EngineRsaPublicKey : EnginePublicKey, RSAPublicKey
{
    private BigInteger modulus;
    private BigInteger publicExponent;

    package(flint) this(string algorithm, immutable(byte)[] encoded, BigInteger modulus, BigInteger publicExponent)
    {
        super(algorithm, encoded);
        this.modulus = modulus;
        this.publicExponent = publicExponent;
    }

    BigInteger getModulus()
    {
        return modulus;
    }

    BigInteger getPublicExponent()
    {
        return publicExponent;
    }

    /// The key's parameters: null, as for Temurin's unrestricted RSA and RSASSA-PSS keys.
    AlgorithmParameterSpec getParams()
    {
        return null;
    }
}

/// An RSA (or RSASSA-PSS) private key with its CRT components: `RSAPrivateCrtKey`.
final class EngineRsaPrivateKey : EnginePrivateKey, RSAPrivateCrtKey
{
    private BigInteger[8] parts; // n, e, d, p, q, dP, dQ, qInv

    package(flint) this(string algorithm, immutable(byte)[] encoded, BigInteger[8] parts)
    {
        super(algorithm, encoded);
        this.parts = parts;
    }

    BigInteger getModulus()
    {
        return parts[0];
    }

    BigInteger getPublicExponent()
    {
        return parts[1];
    }

    BigInteger getPrivateExponent()
    {
        return parts[2];
    }

    BigInteger getPrimeP()
    {
        return parts[3];
    }

    BigInteger getPrimeQ()
    {
        return parts[4];
    }

    BigInteger getPrimeExponentP()
    {
        return parts[5];
    }

    BigInteger getPrimeExponentQ()
    {
        return parts[6];
    }

    BigInteger getCrtCoefficient()
    {
        return parts[7];
    }

    /// The key's parameters: null, as for Temurin's unrestricted RSA keys.
    AlgorithmParameterSpec getParams()
    {
        return null;
    }
}

/// An EC public key: `ECPublicKey` (its curve parameters, `getParams()`, await ECParameterSpec).
final class EngineEcPublicKey : EnginePublicKey, ECPublicKey
{
    private ECPoint w;

    package(flint) this(immutable(byte)[] encoded, ECPoint w)
    {
        super("EC", encoded);
        this.w = w;
    }

    ECPoint getW()
    {
        return w;
    }
}

/// An EC private key: `ECPrivateKey`.
final class EngineEcPrivateKey : EnginePrivateKey, ECPrivateKey
{
    private BigInteger s;

    package(flint) this(immutable(byte)[] encoded, BigInteger s)
    {
        super("EC", encoded);
        this.s = s;
    }

    BigInteger getS()
    {
        return s;
    }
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

@("keys: RSA and EC engine keys expose their components")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;
    import flint.java.security.internal.keypairgenerators : EngineKeyPairGeneratorSpi;

    version (FlintNativeOpenssl)
    {
        auto rsa = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "RSA"));
        rsa.initialize(1024, null);
        auto pair = rsa.generateKeyPair();
        auto pub = cast(RSAPublicKey) pair.getPublic();
        auto priv = cast(RSAPrivateCrtKey) pair.getPrivate();
        assert(pub !is null && priv !is null);
        assert(pub.getModulus().bitLength() == 1024 && pub.getPublicExponent().intValue() == 65_537);
        assert(priv.getModulus().equals(pub.getModulus()));
        assert(priv.getPrimeP().multiply(priv.getPrimeQ()).equals(pub.getModulus()));
        auto ec = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "EC")).generateKeyPair();
        auto ecPub = cast(ECPublicKey) ec.getPublic();
        assert(ecPub !is null && ecPub.getW().getAffineX().bitLength() <= 384);
        assert((cast(ECPrivateKey) ec.getPrivate()).getS().signum() == 1);
    }
}
