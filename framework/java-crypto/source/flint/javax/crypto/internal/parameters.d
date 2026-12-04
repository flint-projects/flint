// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `AlgorithmParameters` implementations of SunJCE's cipher parameters, with Temurin's encodings, checks,
messages and `toString`:
- "AES": an IV of 16 bytes (or 4 or 8, as SunJCE's key wrap IVs) as a DER OCTET STRING;
- "GCM": the IV and tag length as the DER `GCMParameters` SEQUENCE (RFC 5084), the tag length 12 when absent;
- "ChaCha20-Poly1305": a 12-byte nonce as a DER OCTET STRING.

They are opt-in (D-JDK-19): `flint.javax.crypto.parameters.registerCipherParameters()` publishes this module's
`ParametersEngine` to flint:java-security (`flint.java.security.internal.parameters`), which can't import the
`javax.crypto.spec` specs. `AlgorithmParameters.getInstance` then builds these SPIs, and the cipher engine
(`flint.javax.crypto.internal.ciphers`) builds its `getParameters()` and reads `init(..., AlgorithmParameters, ...)`
through the engine's hooks, never importing this module, so a program that doesn't register links none of it. The
parameters are read back through their encoding, as `getParameterSpec(Class)` is not ported (R4). OAEP parameters
have no implementation yet: an OAEP cipher's `getParameters()` is null.
+/
module flint.javax.crypto.internal.parameters;

import flint.java.io.ioexception : IOException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.integer : Integer;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.algorithmparametersspi : AlgorithmParametersSpi;
import flint.java.security.internal.algorithms : Algorithm, Kind, ProviderId;
import flint.java.security.internal.der : DerError, DerInput, DerValue, derInteger, derValue,
    hexDumpBuffer, integer, octetString, readDer, tagOctetString, tagSequence, throwDer;
import flint.java.security.internal.parameters : ParametersEngine, registerParametersEngine;
import flint.java.security.provider : Provider;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.spec.invalidparameterspecexception : InvalidParameterSpecException;
import flint.javax.crypto.spec.gcmparameterspec : GCMParameterSpec;
import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;

@safe:

/// Register this module's engine with flint:java-security (idempotent: the first registration stays).
void ensureRegistered() nothrow
{
    import flint.java.security.internal.parameters : parametersEngine;

    if (parametersEngine() is null)
        registerParametersEngine(new ParametersEngine(&newSpi, &parametersOf, &specOf));
}

// The factory flint:java-security calls for its AlgorithmParameters rows.
private AlgorithmParametersSpi newSpi(immutable(Algorithm)* entry)
{
    switch (entry.kind)
    {
    case Kind.ivParameters, Kind.gcmParameters, Kind.chacha20Poly1305Parameters:
        return new EngineCipherParametersSpi(entry.kind);
    default:
        return null;
    }
}

// Cipher.getParameters(): AlgorithmParameters.getInstance(name, SunJCE) initialized with the cipher's spec, as
// SunJCE's CipherCore, GaloisCounterMode and ChaCha20Cipher build theirs.
private AlgorithmParameters parametersOf(Kind kind, byte[] iv, int tagBits)
{
    const name = kind == Kind.gcmParameters ? "GCM" : kind == Kind.chacha20Poly1305Parameters
        ? "ChaCha20-Poly1305" : "AES";
    auto params = AlgorithmParameters.getInstance(name, Provider.installed(ProviderId.sunJCE));
    if (kind == Kind.gcmParameters)
        params.init(new GCMParameterSpec(tagBits, iv));
    else
        params.init(new IvParameterSpec(iv));
    return params;
}

// Cipher.init(..., params, ...): the spec SunJCE's cipher of `cipher` kind gets from `params`, or its exception.
private AlgorithmParameterSpec specOf(Kind cipher, AlgorithmParameters params)
{
    import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;

    byte[] bytes;
    if (cipher == Kind.aesGcm)
    {
        int bits;
        if (const message = gcmOf(params, bytes, bits))
            throw new InvalidAlgorithmParameterException(new InvalidParameterSpecException(message));
        return new GCMParameterSpec(bits, bytes);
    }
    if (cipher == Kind.chacha20Poly1305)
    {
        // ChaCha20Cipher reads the nonce from the encoding: new DerValue(params.getEncoded()).getOctetString().
        try
        {
            DerValue value;
            if (const error = readDer(params.getEncoded(), value))
                throwDer(error, value);
            if (const error = octetString(value, bytes))
                throwDer(error, value);
        }
        catch (IOException e)
            throw new InvalidAlgorithmParameterException(e);
        if (bytes.length != 12)
            throw new InvalidAlgorithmParameterException("ChaCha20-Poly1305 nonce must be 12 bytes in length");
        return new IvParameterSpec(bytes);
    }
    if (!ivOf(params, bytes))
        throw new InvalidAlgorithmParameterException("Wrong parameter type: IV expected");
    return new IvParameterSpec(bytes);
}

// The IV of parameters an IV-mode cipher accepts (`getParameterSpec(IvParameterSpec.class)` succeeds: AES's and
// ChaCha20-Poly1305's), read from their encoding; false for any other parameters or uninitialized ones.
private bool ivOf(AlgorithmParameters params, out byte[] iv)
{
    if (params.toString() is null)
        return false; // not initialized
    const encoded = params.getEncoded();
    DerValue value;
    if (readDer(encoded, value) != DerError.none || value.tag != tagOctetString)
        return false;
    return octetString(value, iv) == DerError.none;
}

// The IV and tag length in bits of GCM parameters (`getParameterSpec(GCMParameterSpec.class)`), read from their
// encoding. Otherwise the message of the `InvalidParameterSpecException` Java's call throws.
private string gcmOf(AlgorithmParameters params, out byte[] iv, out int tagBits)
{
    if (params.toString() is null)
        return "not initialized";
    const encoded = params.getEncoded();
    DerValue value;
    if (readDer(encoded, value) != DerError.none || value.tag != tagSequence)
        return "Inappropriate parameter specification";
    auto data = value.data();
    DerValue item;
    int tagBytes = 12;
    if (data.octetString(item) != DerError.none || octetString(item, iv) != DerError.none)
        return "Inappropriate parameter specification";
    if (data.available() != 0 && (data.next(item) != DerError.none || integer(item, tagBytes) != DerError.none))
        return "Inappropriate parameter specification";
    tagBits = tagBytes * 8;
    return null;
}

/// SunJCE's `AESParameters`, `GCMParameters` and `ChaCha20Poly1305Parameters`.
final class EngineCipherParametersSpi : AlgorithmParametersSpi
{
    private Kind kind;
    private byte[] iv; // the IV or nonce
    private int tagBytes; // GCM

    this(Kind kind) pure nothrow @nogc
    {
        this.kind = kind;
    }

    protected override void engineInit(AlgorithmParameterSpec paramSpec)
    {
        if (kind == Kind.gcmParameters)
        {
            auto spec = cast(GCMParameterSpec) paramSpec;
            if (spec is null)
                throw new InvalidParameterSpecException("Inappropriate parameter specification");
            tagBytes = spec.getTLen() / 8;
            iv = spec.getIV();
            return;
        }
        auto spec = cast(IvParameterSpec) paramSpec;
        if (spec is null)
            throw new InvalidParameterSpecException("Inappropriate parameter specification");
        auto bytes = spec.getIV();
        if (kind == Kind.chacha20Poly1305Parameters)
        {
            iv = bytes;
            if (bytes.length != 12)
                throw new InvalidParameterSpecException("ChaCha20-Poly1305 nonce must be 12 bytes in length");
            return;
        }
        if (bytes.length != 16 && bytes.length != 4 && bytes.length != 8)
            throw new InvalidParameterSpecException("IV length not 16[4, 8] bytes long");
        iv = bytes;
    }

    protected override void engineInit(byte[] encoded)
    {
        if (encoded is null)
            throwNullPointerException();
        final switch (kind) with (Kind)
        {
        case ivParameters:
            // BlockCipherParamsCore: new DerInputStream(encoded).getOctetString(), nothing after it.
            auto input = DerInput(encoded, 0, 0);
            DerValue value;
            byte[] bytes;
            if (const error = input.octetString(value))
                throwDer(error, value, input.base + input.pos);
            if (const error = octetString(value, bytes))
                throwDer(error, value);
            if (input.available() != 0)
                throw new IOException("IV parsing error: extra data");
            if (bytes.length != 16)
                throw new IOException("IV not 16[4, 8] bytes long");
            iv = bytes;
            return;
        case gcmParameters:
            initGcm(encoded);
            return;
        case chacha20Poly1305Parameters:
            DerValue value;
            byte[] bytes;
            if (const error = readDer(encoded, value))
                throwDer(error, value);
            if (const error = octetString(value, bytes))
                throwDer(error, value);
            iv = bytes;
            if (bytes.length != 12)
                throw new IOException("ChaCha20-Poly1305 nonce must be 12 bytes in length");
            return;
        case digest, random, hmac, secretKey, pbkdf2, aes, aesGcm, chacha20, chacha20Poly1305,
                rsaCipher, rsa, rsaPss, ec, edDsa, xdh, rsaSignature, rsaPssSignature, ecdsa,
                ecdsaP1363, edDsaSignature, ecdh, xdhAgreement:
                assert(0, "not a parameters row");
        }
    }

    // GCMParameters.engineInit(byte[]).
    private void initGcm(byte[] encoded)
    {
        DerValue value;
        if (const error = readDer(encoded, value))
            throwDer(error, value);
        if (value.tag != tagSequence)
            throw new IOException("GCM parameter parsing error: no SEQ tag");
        auto data = value.data();
        DerValue item;
        byte[] bytes;
        if (const error = data.octetString(item))
            throwDer(error, item, data.base + data.pos);
        if (const error = octetString(item, bytes))
            throwDer(error, item);
        int length = 12;
        if (data.available() != 0)
        {
            const at = data.base + data.pos;
            if (const error = data.next(item))
                throwDer(error, item, at);
            if (const error = integer(item, length))
                throwDer(error, item);
            if (length < 12 || length > 16)
                throw new IOException("GCM parameter parsing error: unsupported tag len: " ~ Integer.toString(length));
            if (data.available() != 0)
                throw new IOException("GCM parameter parsing error: extra data");
        }
        iv = bytes;
        tagBytes = length;
    }

    protected override void engineInit(byte[] encoded, string format)
    {
        if (kind == Kind.ivParameters && format !is null && !isAsn1(format))
            throw new IllegalArgumentException("Only support ASN.1 format");
        if (kind == Kind.chacha20Poly1305Parameters && format !is null && !isAsn1(format))
            throw new IOException("Unsupported parameter format: " ~ format);
        engineInit(encoded);
    }

    protected override byte[] engineGetEncoded()
    {
        if (kind == Kind.gcmParameters)
            return derValue(tagSequence, derValue(tagOctetString, iv) ~ derInteger(tagBytes));
        return derValue(tagOctetString, iv);
    }

    protected override byte[] engineGetEncoded(string format)
    {
        if (kind == Kind.chacha20Poly1305Parameters && format !is null && !isAsn1(format))
            throw new IOException("Unsupported encoding format: " ~ format);
        return engineGetEncoded();
    }

    protected override string engineToString()
    {
        if (kind == Kind.chacha20Poly1305Parameters)
            return "\nnonce:\n[" ~ hexDumpBuffer(iv) ~ "]";
        if (kind == Kind.gcmParameters)
            return "\n    iv:\n[" ~ hexDumpBuffer(iv) ~ "]\ntLen(bits):\n" ~ Integer.toString(tagBytes * 8) ~ "\n";
        return "\n    iv:\n[" ~ hexDumpBuffer(iv) ~ "]\n";
    }
}

// String.equalsIgnoreCase(format, "ASN.1"): ASCII letters ignore case, and U+017F (LATIN SMALL LETTER LONG S), whose
// upper case is 'S', matches the 'S', as Java's per-char comparison has it.
private bool isAsn1(scope const(char)[] format) pure nothrow @nogc
{
    static immutable expected = "ASN.1";
    size_t at;
    for (size_t i = 0; i < format.length; i++)
    {
        if (at == expected.length)
            return false;
        char c = format[i];
        if (c == 0xC5 && i + 1 < format.length && format[i + 1] == cast(char) 0xBF && expected[at] == 'S')
        {
            i++; // U+017F
            at++;
            continue;
        }
        if (c >= 'a' && c <= 'z')
            c -= 32;
        if (c != expected[at++])
            return false;
    }
    return at == expected.length;
}

@("cipher parameters: SunJCE's encodings, checks and toString")
unittest
{
    import std.exception : collectException;

    ensureRegistered();
    auto aes = AlgorithmParameters.getInstance("aes");
    assert(aes.getAlgorithm() == "aes" && aes.getProvider().getName() == "SunJCE" && aes.toString() is null);
    auto iv = new byte[16];
    foreach (i, ref value; iv)
        value = cast(byte)(i * 17);
    aes.init(new IvParameterSpec(iv));
    assert(aes.getEncoded() == cast(byte[])[4, 16] ~ iv && aes.getEncoded("RAW") == aes.getEncoded());
    enum dump = "0000: 00 11 22 33 44 55 66 77   88 99 AA BB CC DD EE FF  ..\"3DUfw........\n";
    assert(aes.toString() == "\n    iv:\n[" ~ dump ~ "]\n");
    assert(collectException!InvalidParameterSpecException(aes.init(new IvParameterSpec(iv)))
            .msg == "already initialized");
    assert(collectException!InvalidParameterSpecException(AlgorithmParameters.getInstance("AES")
            .init(new IvParameterSpec(new byte[12]))).msg == "IV length not 16[4, 8] bytes long");
    assert(collectException!IOException(AlgorithmParameters.getInstance("AES").init(cast(byte[])[
        4, 2, 1, 2
    ])).msg == "IV not 16[4, 8] bytes long");
    assert(collectException!IllegalArgumentException(AlgorithmParameters.getInstance("AES")
            .init(aes.getEncoded(), "RAW")).msg == "Only support ASN.1 format");
    auto decoded = AlgorithmParameters.getInstance("AES");
    decoded.init(aes.getEncoded(), "asn.1");
    byte[] read;
    assert(ivOf(decoded, read) && read == iv);

    auto gcm = AlgorithmParameters.getInstance("GCM");
    gcm.init(new GCMParameterSpec(96, new byte[12]));
    assert(gcm.getEncoded() == cast(byte[])[
        0x30, 17, 4, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 12
    ]);
    assert(gcm.toString() == "\n    iv:\n[0000: 00 00 00 00 00 00 00 00   00 00 00 00              ............\n]"
            ~ "\ntLen(bits):\n96\n");
    int bits;
    assert(gcmOf(gcm, read, bits) is null && bits == 96 && read == new byte[12]);
    assert(!ivOf(gcm, read) && gcmOf(aes, read, bits) == "Inappropriate parameter specification");
    assert(collectException!InvalidParameterSpecException(AlgorithmParameters.getInstance("GCM")
            .init(new IvParameterSpec(iv))).msg == "Inappropriate parameter specification");
    auto noTag = AlgorithmParameters.getInstance("GCM");
    noTag.init(cast(byte[])[0x30, 3, 4, 1, 7]);
    assert(gcmOf(noTag, read, bits) is null && bits == 96 && read == [7]);
    assert(collectException!IOException(AlgorithmParameters.getInstance("GCM")
            .init(cast(byte[])[0x30, 6, 4, 1, 7, 2, 1, 17])).msg
            == "GCM parameter parsing error: unsupported tag len: 17");
    assert(collectException!IOException(AlgorithmParameters.getInstance("GCM").init(cast(byte[])[
        4, 1, 7
    ])).msg == "GCM parameter parsing error: no SEQ tag");

    auto poly = AlgorithmParameters.getInstance("ChaCha20-Poly1305");
    poly.init(new IvParameterSpec(new byte[12]));
    assert(poly.getEncoded() == cast(byte[])[4, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    assert(poly.toString() == "\nnonce:\n[0000: 00 00 00 00 00 00 00 00   00 00 00 00              ............\n]");
    assert(collectException!IOException(poly.getEncoded("PEM")).msg == "Unsupported encoding format: PEM");
    assert(collectException!InvalidParameterSpecException(AlgorithmParameters.getInstance("ChaCha20-Poly1305")
            .init(new IvParameterSpec(new byte[8]))).msg == "ChaCha20-Poly1305 nonce must be 12 bytes in length");
    assert(isAsn1("asn.1") && isAsn1("aſn.1") && !isAsn1("ASN.") && !isAsn1("ASN.11"));
}
