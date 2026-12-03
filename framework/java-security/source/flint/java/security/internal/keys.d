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
import flint.java.security.interfaces.edecprivatekey : EdECPrivateKey;
import flint.java.security.interfaces.edecpublickey : EdECPublicKey;
import flint.java.security.interfaces.ecpublickey : ECPublicKey;
import flint.java.security.interfaces.rsaprivatecrtkey : RSAPrivateCrtKey;
import flint.java.security.interfaces.rsapublickey : RSAPublicKey;
import flint.java.security.interfaces.xecprivatekey : XECPrivateKey;
import flint.java.security.interfaces.xecpublickey : XECPublicKey;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.spec.ecpoint : ECPoint;
import flint.java.security.spec.edecpoint : EdECPoint;
import flint.java.security.spec.namedparameterspec : NamedParameterSpec;
import flint.java.security.key : Key;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;
import flint.java.util.optional : Optional;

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
/// `RSAPublicKey` and EC keys `ECPublicKey`, with their components read from OpenSSL; EdDSA keys `EdECPublicKey` and
/// XDH keys `XECPublicKey`, read from the encoding.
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
    if (auto curve = curveOf(type))
    {
        const raw = rawPublic(encoded);
        if (raw.length == curve.bytes)
            return curveKey(curve, encoded, raw);
    }
    return new EnginePublicKey(javaAlgorithm(type), encoded);
}

/// The private half of a native key as an engine key, or null when OpenSSL can't encode it. RSA keys implement
/// `RSAPrivateCrtKey`, EC keys `ECPrivateKey`, EdDSA keys `EdECPrivateKey` and XDH keys `XECPrivateKey`.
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
    if (auto curve = curveOf(type))
    {
        const raw = rawPrivate(encoded);
        if (raw.length == curve.bytes)
            return curvePrivateKey(curve, encoded, raw);
    }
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

// ---------------------------------------------------------------------------------------------------------------
// EdDSA and XDH keys (RFC 8032, RFC 7748): their curve's name, the raw key and its Java form. SunEC keeps the same
// three: an EdDSA public key is the encoded point (y little-endian, x's parity in the top bit), an XDH public key the
// u-coordinate (little-endian, X25519's unused top bit cleared), a private key the raw bytes. The X.509 and PKCS#8
// encodings are the RFC 8410 ones, which OpenSSL writes and reads.

/// One EdDSA or XDH curve.
struct Curve
{
    string name; /// Java's parameter name, `NamedParameterSpec.getName()`.
    PkeyType type; /// OpenSSL's key type.
    immutable(byte)[] oid; /// The algorithm OID's contents octets.
    int bytes; /// The raw key length.
    int bits; /// The field size in bits (XDH's u-coordinate).
}

/// Ed25519, Ed448, X25519 and X448.
immutable Curve[4] curves = [
    Curve("Ed25519", PkeyType.ed25519, [0x2b, 0x65, 0x70], 32, 255),
    Curve("Ed448", PkeyType.ed448, [0x2b, 0x65, 0x71], 57, 448),
    Curve("X25519", PkeyType.x25519, [0x2b, 0x65, 0x6e], 32, 255),
    Curve("X448", PkeyType.x448, [0x2b, 0x65, 0x6f], 56, 448),
];

/// The curve of an OpenSSL key type, or null.
immutable(Curve)* curveOf(PkeyType type) pure nothrow @nogc
{
    foreach (ref curve; curves)
        if (curve.type == type)
            return &curve;
    return null;
}

/// Whether `curve` is an EdDSA curve (else XDH).
bool isEdDsa(ref immutable Curve curve) pure nothrow @nogc
{
    return curve.type == PkeyType.ed25519 || curve.type == PkeyType.ed448;
}

/// The curve whose name equals `name` ignoring case, as SunEC's `ParametersMap.getByName` compares, or null.
immutable(Curve)* curveNamed(scope const(char)[] name) pure nothrow @nogc
{
    foreach (ref curve; curves)
    {
        if (curve.name.length != name.length)
            continue;
        bool same = true;
        foreach (i, c; name)
            same &= (c >= 'A' && c <= 'Z' ? c + 32 : c) == (curve.name[i] >= 'A'
                    && curve.name[i] <= 'Z' ? curve.name[i] + 32 : curve.name[i]);
        if (same)
            return &curve;
    }
    return null;
}

/// The curve whose OID contents are `oid`, or null.
immutable(Curve)* curveWithOid(scope const(byte)[] oid) pure nothrow @nogc
{
    foreach (ref curve; curves)
        if (curve.oid == oid)
            return &curve;
    return null;
}

/// The raw key of an RFC 8410 SubjectPublicKeyInfo (the BIT STRING's bits), or null when it isn't one.
const(byte)[] rawPublic(const(byte)[] encoded) pure nothrow @nogc
{
    import flint.java.security.internal.der : DerError, DerValue, readDer;

    DerValue info, algorithm, bits;
    if (readDer(encoded, info) != DerError.none)
        return null;
    auto items = info.data();
    if (items.next(algorithm) != DerError.none || items.next(bits) != DerError.none || bits.tag != 3
            || bits.content.length < 1 || bits.content[0] != 0)
        return null;
    return bits.content[1 .. $];
}

/// The raw key of an RFC 8410 OneAsymmetricKey (the inner OCTET STRING), or null when it isn't one.
const(byte)[] rawPrivate(const(byte)[] encoded) pure nothrow @nogc
{
    import flint.java.security.internal.der : DerError, DerValue, readDer, tagOctetString;

    DerValue info, version_, algorithm, item, key;
    if (readDer(encoded, info) != DerError.none)
        return null;
    auto items = info.data();
    if (items.next(version_) != DerError.none || items.next(algorithm) != DerError.none)
        return null;
    if (items.octetString(item) != DerError.none || readDer(item.content, key) != DerError.none)
        return null;
    if (key.tag != tagOctetString)
        return null;
    return key.content;
}

/// The OID contents of an encoded key's algorithm (X.509 or PKCS#8), or null.
const(byte)[] algorithmOid(const(byte)[] encoded, bool isPrivate) pure nothrow @nogc
{
    import flint.java.security.internal.der : DerError, DerValue, readDer, tagObjectId;

    DerValue info, item, oid;
    if (readDer(encoded, info) != DerError.none)
        return null;
    auto items = info.data();
    if ((isPrivate && items.next(item) != DerError.none) || items.next(item) != DerError.none)
        return null;
    auto algorithm = item.data();
    if (algorithm.next(oid) != DerError.none || oid.tag != tagObjectId)
        return null;
    return oid.content;
}

/// The X.509 encoding of a raw public key.
immutable(byte)[] curvePublicEncoding(ref immutable Curve curve, scope const(byte)[] raw) pure nothrow
{
    import flint.java.security.internal.der : derValue, tagObjectId, tagSequence;

    const algorithm = derValue(tagSequence, derValue(tagObjectId, curve.oid));
    return immutableBytes(cast(ubyte[]) derValue(tagSequence, algorithm ~ derValue(3, cast(byte[])[
        0
    ] ~ raw)));
}

/// The PKCS#8 encoding of a raw private key.
immutable(byte)[] curvePrivateEncoding(ref immutable Curve curve, scope const(byte)[] raw) pure nothrow
{
    import flint.java.security.internal.der : derInteger, derValue, tagObjectId, tagOctetString, tagSequence;

    const algorithm = derValue(tagSequence, derValue(tagObjectId, curve.oid));
    auto inner = derValue(tagOctetString, raw);
    auto der = derValue(tagSequence, derInteger(0) ~ algorithm ~ derValue(tagOctetString, inner));
    scope (exit)
    {
        der[] = 0;
        inner[] = 0;
    }
    return immutableBytes(cast(ubyte[]) der);
}

/// The engine key of a raw public key and its encoding: `EdECPublicKey` or `XECPublicKey`.
EnginePublicKey curveKey(immutable(Curve)* curve, immutable(byte)[] encoded, scope const(byte)[] raw)
{
    auto bytes = raw.dup;
    auto params = new NamedParameterSpec(curve.name);
    if (isEdDsa(*curve))
    {
        // EdDSAPublicKeyImpl.byteArrayToEdPoint: the top bit is x's parity, the rest y little-endian.
        const xOdd = (bytes[$ - 1] & 0x80) != 0;
        bytes[$ - 1] &= 0x7f;
        reverse(bytes);
        return new EngineEdEcPublicKey(params, encoded, new EdECPoint(xOdd, new BigInteger(1, bytes)));
    }
    reverse(bytes);
    if (curve.bits % 8 != 0)
        bytes[0] &= (1 << (curve.bits % 8)) - 1;
    return new EngineXecPublicKey(params, encoded, new BigInteger(1, bytes));
}

/// The engine key of a raw private key and its encoding: `EdECPrivateKey` or `XECPrivateKey`.
EnginePrivateKey curvePrivateKey(immutable(Curve)* curve, immutable(byte)[] encoded, scope const(byte)[] raw)
{
    auto params = new NamedParameterSpec(curve.name);
    if (isEdDsa(*curve))
        return new EngineEdEcPrivateKey(params, encoded, immutableBytes(cast(const(ubyte)[]) raw));
    return new EngineXecPrivateKey(params, encoded, immutableBytes(cast(const(ubyte)[]) raw));
}

/// The raw public key of an EdDSA point, as `EdDSAPublicKeyImpl(params, point)` encodes it: y's low bytes
/// little-endian, padded or cut to the key length, x's parity in the top bit.
byte[] edPointBytes(ref immutable Curve curve, EdECPoint point)
{
    auto bytes = littleEndian(point.getY().toByteArray(), curve.bytes);
    if (point.isXOdd())
        bytes[$ - 1] |= cast(byte) 0x80;
    return bytes;
}

/// The raw public key of an XDH u-coordinate, as `XDHPublicKeyImpl(params, u)` encodes it, and u modulo p.
byte[] xecUBytes(ref immutable Curve curve, BigInteger u, out BigInteger reduced)
{
    auto one = BigInteger.valueOf(1);
    // p = 2^255 - 19 (X25519) or 2^448 - 2^224 - 1 (X448).
    auto p = curve.bits == 255 ? one.shiftLeft(255)
        .subtract(BigInteger.valueOf(19)) : one.shiftLeft(448).subtract(one.shiftLeft(224)).subtract(one);
    reduced = u.mod(p);
    return littleEndian(reduced.toByteArray(), curve.bytes);
}

// A big-endian two's complement array reversed and cut or zero-padded to `length` (Arrays.copyOf).
private byte[] littleEndian(byte[] bigEndian, int length) pure nothrow
{
    reverse(bigEndian);
    auto result = new byte[length];
    const n = bigEndian.length < length ? bigEndian.length : length;
    result[0 .. n] = bigEndian[0 .. n];
    return result;
}

private void reverse(byte[] bytes) pure nothrow @nogc
{
    foreach (i; 0 .. bytes.length / 2)
    {
        const t = bytes[i];
        bytes[i] = bytes[$ - 1 - i];
        bytes[$ - 1 - i] = t;
    }
}

/// An EdDSA public key: `EdECPublicKey`.
final class EngineEdEcPublicKey : EnginePublicKey, EdECPublicKey
{
    private NamedParameterSpec params;
    private EdECPoint point;

    package(flint) this(NamedParameterSpec params, immutable(byte)[] encoded, EdECPoint point)
    {
        super("EdDSA", encoded);
        this.params = params;
        this.point = point;
    }

    NamedParameterSpec getParams()
    {
        return params;
    }

    EdECPoint getPoint()
    {
        return point;
    }
}

/// An EdDSA private key: `EdECPrivateKey`, its bytes a copy each call.
final class EngineEdEcPrivateKey : EnginePrivateKey, EdECPrivateKey
{
    private NamedParameterSpec params;
    private immutable(byte)[] h;

    package(flint) this(NamedParameterSpec params, immutable(byte)[] encoded, immutable(byte)[] h)
    {
        super("EdDSA", encoded);
        this.params = params;
        this.h = h;
    }

    NamedParameterSpec getParams()
    {
        return params;
    }

    Optional!(byte[]) getBytes()
    {
        return Optional!(byte[]).of(h.dup);
    }
}

/// An XDH public key: `XECPublicKey`.
final class EngineXecPublicKey : EnginePublicKey, XECPublicKey
{
    private NamedParameterSpec params;
    private BigInteger u;

    package(flint) this(NamedParameterSpec params, immutable(byte)[] encoded, BigInteger u)
    {
        super("XDH", encoded);
        this.params = params;
        this.u = u;
    }

    AlgorithmParameterSpec getParams()
    {
        return params;
    }

    BigInteger getU()
    {
        return u;
    }
}

/// An XDH private key: `XECPrivateKey`, its scalar a copy each call.
final class EngineXecPrivateKey : EnginePrivateKey, XECPrivateKey
{
    private NamedParameterSpec params;
    private immutable(byte)[] k;

    package(flint) this(NamedParameterSpec params, immutable(byte)[] encoded, immutable(byte)[] k)
    {
        super("XDH", encoded);
        this.params = params;
        this.k = k;
    }

    AlgorithmParameterSpec getParams()
    {
        return params;
    }

    Optional!(byte[]) getScalar()
    {
        return Optional!(byte[]).of(k.dup);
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
