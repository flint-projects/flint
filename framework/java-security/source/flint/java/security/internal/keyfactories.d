// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `KeyFactory` implementations over the pinned OpenSSL: keys from their X.509 (`X509EncodedKeySpec`) and
PKCS#8 (`PKCS8EncodedKeySpec`) encodings, for RSA, RSASSA-PSS, EC, EdDSA and XDH.

EdDSA and XDH also take SunEC's specs (`EdECPublicKeySpec`, `EdECPrivateKeySpec`, `XECPublicKeySpec`,
`XECPrivateKeySpec`) and translate any `EdECKey` or `XECKey`, with SunEC's checks and messages. The RSA and EC
specs (`RSAPublicKeySpec`, `ECPrivateKeySpec`, ...) are rejected with Temurin's messages.
+/
module flint.java.security.internal.keyfactories;

import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, PkeyType;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.internal.keys : Curve, curveKey, curveNamed, curveOf, curvePrivateEncoding,
    curvePrivateKey, curvePublicEncoding, edPointBytes, EnginePrivateKey, EnginePublicKey, isEdDsa,
    loadPrivate, loadPublic, privateKeyOf, publicKeyOf, xecUBytes;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.keyfactoryspi : KeyFactorySpi;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.publickey : PublicKey;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.spec.invalidkeyspecexception : InvalidKeySpecException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.spec.pkcs8encodedkeyspec : PKCS8EncodedKeySpec;
import flint.java.security.spec.x509encodedkeyspec : X509EncodedKeySpec;
import flint.java.util.optional : Optional;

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
        if (spec is null && (entry.kind == Kind.edDsa || entry.kind == Kind.xdh))
            return curvePublic(keySpec);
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
        if (spec is null && (entry.kind == Kind.edDsa || entry.kind == Kind.xdh))
            return curvePrivate(keySpec);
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
        if (entry.kind == Kind.edDsa || entry.kind == Kind.xdh)
            return translateCurveKey(key);
        if (cast(EnginePublicKey) key !is null || cast(EnginePrivateKey) key !is null)
            return sameKind(key);
        NativeKey native;
        if (cast(PublicKey) key !is null && loadPublic(key, native) && accepts(native.type()))
            return publicKeyOf(native);
        if (cast(PrivateKey) key !is null && loadPrivate(key, native) && accepts(native.type()))
            return privateKeyOf(native);
        throw new InvalidKeyException("Unsupported key type or format: " ~ key.getAlgorithm());
    }

    // EdDSAKeyFactory and XDHKeyFactory: a key from an EdECPublicKeySpec or XECPublicKeySpec.
    private PublicKey curvePublic(KeySpec keySpec)
    {
        import flint.java.math.biginteger : BigInteger;
        import flint.java.security.spec.edecpublickeyspec : EdECPublicKeySpec;
        import flint.java.security.spec.xecpublickeyspec : XECPublicKeySpec;

        if (entry.kind == Kind.edDsa)
        {
            auto spec = cast(EdECPublicKeySpec) keySpec;
            if (spec is null)
                throw new InvalidKeySpecException(onlyEncoded(true));
            auto curve = specCurve(spec.getParams());
            const raw = edPointBytes(*curve, spec.getPoint());
            return curveKey(curve, curvePublicEncoding(*curve, raw), raw);
        }
        auto spec = cast(XECPublicKeySpec) keySpec;
        if (spec is null)
            throw new InvalidKeySpecException(onlyEncoded(true));
        auto curve = specCurve(spec.getParams());
        BigInteger u;
        const raw = xecUBytes(*curve, spec.getU(), u);
        return curveKey(curve, curvePublicEncoding(*curve, raw), raw);
    }

    // EdDSAKeyFactory and XDHKeyFactory: a key from an EdECPrivateKeySpec or XECPrivateKeySpec.
    private PrivateKey curvePrivate(KeySpec keySpec)
    {
        import flint.java.security.spec.edecprivatekeyspec : EdECPrivateKeySpec;
        import flint.java.security.spec.xecprivatekeyspec : XECPrivateKeySpec;

        byte[] raw;
        immutable(Curve)* curve;
        if (entry.kind == Kind.edDsa)
        {
            auto spec = cast(EdECPrivateKeySpec) keySpec;
            if (spec is null)
                throw new InvalidKeySpecException(onlyEncoded(false));
            curve = specCurve(spec.getParams());
            raw = spec.getBytes();
        }
        else
        {
            auto spec = cast(XECPrivateKeySpec) keySpec;
            if (spec is null)
                throw new InvalidKeySpecException(onlyEncoded(false));
            curve = specCurve(spec.getParams());
            raw = spec.getScalar();
        }
        scope (exit)
            raw[] = 0;
        if (const message = lengthError(*curve, raw.length))
            throw new InvalidKeySpecException(new InvalidKeyException(message));
        return curvePrivateKey(curve, curvePrivateEncoding(*curve, raw), raw);
    }

    // An engine key this factory accepts as it is, or Java's InvalidKeyException.
    private Key sameKind(Key key)
    {
        NativeKey native;
        const isPublic = cast(EnginePublicKey) key !is null;
        if ((isPublic ? loadPublic(key, native) : loadPrivate(key, native)) && accepts(native.type()))
            return key;
        throw new InvalidKeyException("Key must be of type " ~ entry.name);
    }

    // SunEC's translateKey: an EdECKey or XECKey is rebuilt from its components; another key from its encoding.
    private Key translateCurveKey(Key key)
    {
        import flint.java.security.interfaces.edeckey : EdECKey;
        import flint.java.security.interfaces.xeckey : XECKey;

        const edDsa = entry.kind == Kind.edDsa;
        if (edDsa ? cast(EdECKey) key !is null : cast(XECKey) key !is null)
            return componentKey(key, edDsa);
        return encodedCurveKey(key, edDsa);
    }

    // translateKey of another X.509 or PKCS#8 key: SunEC decodes it and checks its OID and the locked curve.
    private Key encodedCurveKey(Key key, bool edDsa)
    {
        const isPublic = cast(PublicKey) key !is null && key.getFormat() == "X.509";
        const isPrivate = !isPublic && cast(PrivateKey) key !is null && key.getFormat() == "PKCS#8";
        if (!isPublic && !isPrivate)
            throw new InvalidKeyException("Unsupported key type or format");
        NativeKey native;
        if (!(isPublic ? loadPublic(key, native) : loadPrivate(key, native)))
            throw new InvalidKeyException("Invalid " ~ entry.name ~ (isPublic ? " public" : " private")
                    ~ " key encoding");
        auto curve = curveOf(native.type());
        if (curve is null || isEdDsa(*curve) != edDsa)
            throw new InvalidKeyException("Unsupported OID: " ~ oidText(key.getEncoded(), isPrivate));
        if (const message = lockedMessage(curve))
            throw new InvalidKeyException(message);
        return isPublic ? cast(Key) publicKeyOf(native) : privateKeyOf(native);
    }

    // translateKey of an EdECKey (edDsa) or XECKey: the key rebuilt from its point, u or private bytes.
    private Key componentKey(Key key, bool edDsa)
    {
        import flint.java.math.biginteger : BigInteger;
        import flint.java.security.interfaces.edeckey : EdECKey;
        import flint.java.security.interfaces.edecprivatekey : EdECPrivateKey;
        import flint.java.security.interfaces.edecpublickey : EdECPublicKey;
        import flint.java.security.interfaces.xeckey : XECKey;
        import flint.java.security.interfaces.xecprivatekey : XECPrivateKey;
        import flint.java.security.interfaces.xecpublickey : XECPublicKey;

        auto curve = edDsa ? keyCurve((cast(EdECKey) key).getParams()) : keyCurve((cast(XECKey) key).getParams());
        if (auto pub = cast(EdECPublicKey) key)
        {
            const raw = edPointBytes(*curve, pub.getPoint());
            return curveKey(curve, curvePublicEncoding(*curve, raw), raw);
        }
        if (auto pub = cast(XECPublicKey) key)
        {
            BigInteger u;
            const raw = xecUBytes(*curve, pub.getU(), u);
            return curveKey(curve, curvePublicEncoding(*curve, raw), raw);
        }
        Optional!(byte[]) bytes;
        if (edDsa && cast(EdECPrivateKey) key !is null)
            bytes = (cast(EdECPrivateKey) key).getBytes();
        else if (!edDsa && cast(XECPrivateKey) key !is null)
            bytes = (cast(XECPrivateKey) key).getScalar();
        else
            throw new InvalidKeyException(edDsa ? "Unsupported EdECKey subclass" : "Unsupported XECKey subclass");
        if (!bytes.isPresent())
            throw new InvalidKeyException("No private key data");
        auto raw = bytes.get();
        scope (exit)
            raw[] = 0;
        if (const message = lengthError(*curve, raw.length))
            throw new InvalidKeyException(message);
        return curvePrivateKey(curve, curvePrivateEncoding(*curve, raw), raw);
    }

    // XECParameters.get / EdDSAParameters.get(exception, spec), then checkLockedParams: the curve, or null with
    // SunEC's message in `message`.
    private immutable(Curve)* curveFor(AlgorithmParameterSpec params, out string message)
    {
        import flint.java.security.spec.namedparameterspec : NamedParameterSpec;

        auto named = cast(NamedParameterSpec) params;
        if (named is null)
        {
            message = "Only NamedParameterSpec is supported.";
            return null;
        }
        auto curve = curveNamed(named.getName());
        if (curve is null || isEdDsa(*curve) != (entry.kind == Kind.edDsa))
        {
            message = "Unsupported name: " ~ named.getName();
            return null;
        }
        message = lockedMessage(curve);
        return message is null ? curve : null;
    }

    // checkLockedParams: a factory for one curve ("Ed25519", "X448") takes only that curve.
    private string lockedMessage(immutable(Curve)* curve)
    {
        return entry.nativeName.length != 0 && !equalsUpper(curve.name, entry.nativeName)
            ? "Parameters must be " ~ entry.name : null;
    }

    // curveFor for the key specs: InvalidKeySpecException.
    private immutable(Curve)* specCurve(AlgorithmParameterSpec params)
    {
        string message;
        auto curve = curveFor(params, message);
        if (curve is null)
            throw new InvalidKeySpecException(message);
        return curve;
    }

    // curveFor for translateKey: InvalidKeyException.
    private immutable(Curve)* keyCurve(AlgorithmParameterSpec params)
    {
        string message;
        auto curve = curveFor(params, message);
        if (curve is null)
            throw new InvalidKeyException(message);
        return curve;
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
            return isPublic ? "Only X509EncodedKeySpec and EdECPublicKeySpec are supported"
                : "Only PKCS8EncodedKeySpec and EdECPrivateKeySpec supported";
        case xdh:
            return isPublic ? "Only X509EncodedKeySpec and XECPublicKeySpec are supported"
                : "Only PKCS8EncodedKeySpec and XECPrivateKeySpec supported";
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

// EdDSAPrivateKeyImpl and XDHPrivateKeyImpl.checkLength's message, or null for the right length.
private string lengthError(ref immutable Curve curve, size_t length) pure nothrow
{
    if (length == curve.bytes)
        return null;
    const expected = "key length must be " ~ decimal(curve.bytes);
    return isEdDsa(curve) ? "key length is " ~ decimal(length) ~ ", " ~ expected : expected;
}

// A length's decimal digits. Not Integer.toString: its template instance in this module's object would make the
// archive resolve every probe's Integer.toString to this object (and its imports' module records).
private string decimal(size_t value) pure nothrow
{
    char[20] digits;
    size_t start = digits.length;
    do
    {
        digits[--start] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value != 0);
    return digits[start .. $].idup;
}

// A curve name against an OpenSSL name (ED25519, X448): ASCII letters compare in upper case.
private bool equalsUpper(scope const(char)[] name, scope const(char)[] upper) pure nothrow @nogc
{
    if (name.length != upper.length)
        return false;
    foreach (i, c; name)
        if ((c >= 'a' && c <= 'z' ? c - 32 : c) != upper[i])
            return false;
    return true;
}

// The dotted algorithm OID of an encoded key, for SunEC's "Unsupported OID" message.
private string oidText(scope const(byte)[] encoded, bool isPrivate) pure nothrow
{
    import flint.java.security.internal.der : oidString;
    import flint.java.security.internal.keys : algorithmOid;

    return oidString(algorithmOid(encoded, isPrivate));
}
