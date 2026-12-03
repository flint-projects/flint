// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `Signature` implementations over the pinned OpenSSL: PKCS#1 v1.5 RSA (`SHA256withRSA`, ...,
`NONEwithRSA`), RSASSA-PSS, ECDSA in DER and IEEE P1363 formats (`SHA256withECDSA`,
`SHA256withECDSAinP1363Format`, `NONEwithECDSA`) and EdDSA (Ed25519, Ed448), with Temurin's state rules.

Digesting signatures stream through OpenSSL; EdDSA and the NONEwith* forms buffer the message, as Temurin does.
OpenSSL draws ECDSA nonces from its own DRBG; a `SecureRandom` passed to `initSign` is accepted and not used.
+/
module flint.java.security.internal.signatures;

import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.ffi.crypto : CryptoStatus, NativeKey, NativeSign, PkeyType, RsaPadding;
import flint.java.security.internal.algorithms : Algorithm, Kind, lookup, ServiceType;
import flint.java.security.internal.keys : loadPrivate, loadPublic;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;
import flint.java.security.signatureexception : SignatureException;
import flint.java.security.signaturespi : SignatureSpi;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.engine.aot.any : Any;

@safe:

/// The `SignatureSpi` of a `Kind.rsaSignature`, `rsaPssSignature`, `ecdsa`, `ecdsaP1363` or `edDsaSignature` row.
final class EngineSignatureSpi : SignatureSpi
{
    private immutable(Algorithm)* entry;
    private NativeSign context;
    private Key key; // the initialized key, kept to restart with new PSS parameters
    private bool verifying;
    private string pssDigest; // OpenSSL names; empty until RSASSA-PSS parameters are set
    private string pssMgf1;
    private int pssSalt;
    private size_t rawLength; // NONEwithECDSA's buffered length

    this(immutable(Algorithm)* entry) pure nothrow @nogc
    {
        this.entry = entry;
    }

    protected override void engineInitVerify(PublicKey publicKey)
    {
        start(publicKey, true);
    }

    protected override void engineInitSign(PrivateKey privateKey)
    {
        start(privateKey, false);
    }

    protected override void engineUpdate(byte b)
    {
        byte[1] one = [b];
        update(one[]);
    }

    protected override void engineUpdate(byte[] b, int off, int len)
    {
        update(b[off .. off + len]);
    }

    protected override byte[] engineSign()
    {
        ensureParameters();
        checkRawLength();
        size_t bound;
        if (context.maxLength(bound) != CryptoStatus.ok)
            throw new SignatureException("object not initialized for signing");
        auto output = new byte[bound + 16];
        size_t length;
        const status = context.sign(cast(ubyte[]) output, length);
        rawLength = 0;
        if (status != CryptoStatus.ok)
            throw new SignatureException("OpenSSL signing failed");
        return output[0 .. length];
    }

    protected override bool engineVerify(byte[] sigBytes)
    {
        ensureParameters();
        checkRawLength();
        rawLength = 0;
        switch (context.verify(cast(const(ubyte)[]) sigBytes))
        {
        case CryptoStatus.ok:
            return true;
        case CryptoStatus.mismatch:
            return false;
        case CryptoStatus.encoding:
            throw new SignatureException("Invalid encoding for signature");
        default:
            throw new SignatureException("OpenSSL verification failed");
        }
    }

    protected override void engineSetParameter(AlgorithmParameterSpec params)
    {
        import flint.java.security.spec.mgf1parameterspec : MGF1ParameterSpec;
        import flint.java.security.spec.pssparameterspec : PSSParameterSpec;

        if (entry.kind != Kind.rsaPssSignature)
        {
            if (params !is null)
                throw new InvalidAlgorithmParameterException("No parameters accepted");
            return;
        }
        auto pss = cast(PSSParameterSpec) params;
        if (pss is null)
            throw new InvalidAlgorithmParameterException("Only PSSParameterSpec is supported");
        auto digest = lookup(ServiceType.messageDigest, pss.getDigestAlgorithm());
        auto mgf = cast(MGF1ParameterSpec) pss.getMGFParameters();
        if (!equalsIgnoreCase(pss.getMGFAlgorithm(), "MGF1") || mgf is null)
            throw new InvalidAlgorithmParameterException("Only supports MGF1");
        auto mgfDigest = lookup(ServiceType.messageDigest, mgf.getDigestAlgorithm());
        if (digest is null || digest.nativeName == "MD5")
            throw new InvalidAlgorithmParameterException("Unsupported digest algorithm: " ~ pss.getDigestAlgorithm());
        if (mgfDigest is null || mgfDigest.nativeName == "MD5")
            throw new InvalidAlgorithmParameterException(
                    "Unsupported MGF1 digest algorithm: " ~ mgf.getDigestAlgorithm());
        if (pss.getTrailerField() != PSSParameterSpec.TRAILER_FIELD_BC)
            throw new InvalidAlgorithmParameterException("Only supports TrailerFieldBC(1)");
        pssDigest = digest.nativeName;
        pssMgf1 = mgfDigest.nativeName;
        pssSalt = pss.getSaltLength();
        if (key !is null)
            start(key, verifying);
    }

    protected override AlgorithmParameters engineGetParameters()
    {
        return null;
    }

    deprecated protected override void engineSetParameter(string param, Any value)
    {
        throw new UnsupportedOperationException("setParameter() not supported");
    }

    deprecated protected override Any engineGetParameter(string param)
    {
        throw new UnsupportedOperationException("getParameter() not supported");
    }

    private void start(Key newKey, bool verify)
    {
        NativeKey native;
        const loaded = verify ? loadPublic(newKey, native) : loadPrivate(newKey, native);
        if (!loaded || !accepts(native.type()))
            throw new InvalidKeyException(newKey is null
                    ? "Key must not be null" : "Unsupported key type: " ~ newKey.getAlgorithm());
        key = newKey;
        verifying = verify;
        rawLength = 0;
        context.close();
        if (entry.kind == Kind.rsaPssSignature && pssDigest.length == 0)
            return; // RSASSA-PSS waits for its parameters
        RsaPadding padding = RsaPadding.standard;
        // EdDSA's native name is its curve: it signs the message itself.
        string digest = entry.kind == Kind.edDsaSignature ? null : entry.nativeName;
        if (entry.kind == Kind.rsaSignature)
            padding = RsaPadding.pkcs1;
        else if (entry.kind == Kind.rsaPssSignature)
        {
            padding = RsaPadding.pss;
            digest = pssDigest;
        }
        const status = context.open(native, verify, digest, padding, pssSalt,
                entry.kind == Kind.rsaPssSignature ? pssMgf1 : null, entry.kind == Kind.ecdsaP1363);
        if (status != CryptoStatus.ok)
            throw new InvalidKeyException("OpenSSL rejected the " ~ entry.name ~ " key");
    }

    private void update(scope const(byte)[] input)
    {
        ensureParameters();
        if (entry.kind == Kind.ecdsa || entry.kind == Kind.ecdsaP1363)
            if (entry.nativeName.length == 0)
            {
                rawLength += input.length;
                if (rawLength > 64)
                    return; // RawECDSA stops buffering; sign and verify report it
            }
        if (context.update(cast(const(ubyte)[]) input) != CryptoStatus.ok)
            throw new SignatureException("OpenSSL signature update failed");
    }

    private void ensureParameters() const
    {
        if (entry.kind == Kind.rsaPssSignature && key !is null && pssDigest.length == 0)
            throw new SignatureException("Parameters required for RSASSA-PSS signatures");
    }

    private void checkRawLength()
    {
        if (rawLength > 64)
        {
            rawLength = 0;
            if (key !is null)
                start(key, verifying);
            throw new SignatureException("Message digest is too long");
        }
    }

    // Whether this algorithm signs with keys of an OpenSSL type.
    private bool accepts(PkeyType type) const pure nothrow @nogc
    {
        switch (entry.kind)
        {
        case Kind.rsaSignature:
            return type == PkeyType.rsa;
        case Kind.rsaPssSignature:
            return type == PkeyType.rsa || type == PkeyType.rsaPss;
        case Kind.ecdsa:
        case Kind.ecdsaP1363:
            return type == PkeyType.ec;
        case Kind.edDsaSignature:
            return entry.nativeName == "ED25519" ? type == PkeyType.ed25519
                : entry.nativeName == "ED448" ? type == PkeyType.ed448 : type == PkeyType.ed25519
                || type == PkeyType.ed448;
        default:
            return false;
        }
    }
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

@("Signature SPI: sign and verify round trips for each family")
unittest
{
    import flint.java.security.internal.keypairgenerators : EngineKeyPairGeneratorSpi;
    import flint.java.security.spec.mgf1parameterspec : MGF1ParameterSpec;
    import flint.java.security.spec.pssparameterspec : PSSParameterSpec;

    version (FlintNativeOpenssl)
    {
        static EngineSignatureSpi spi(string name)
        {
            return new EngineSignatureSpi(lookup(ServiceType.signature, name));
        }

        auto message = cast(byte[]) "The quick brown fox".dup;
        foreach (pair; [
                ["EC", "SHA256withECDSA"], ["EC", "SHA384withECDSAinP1363Format"],
                ["Ed25519", "Ed25519"], ["Ed448", "EdDSA"], ["RSA", "SHA256withRSA"],
                ["EC", "NONEwithECDSA"]
            ])
        {
            auto generator = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, pair[0]));
            if (pair[0] == "RSA")
                generator.initialize(1024, null);
            auto keys = generator.generateKeyPair();
            auto signer = spi(pair[1]);
            signer.engineInitSign(keys.getPrivate());
            signer.engineUpdate(message, 0, cast(int) message.length);
            auto signature = signer.engineSign();
            if (pair[1] == "SHA384withECDSAinP1363Format")
                assert(signature.length == 96);
            auto verifier = spi(pair[1]);
            verifier.engineInitVerify(keys.getPublic());
            verifier.engineUpdate(message, 0, cast(int) message.length);
            assert(verifier.engineVerify(signature), pair[1]);
            // The context restarts after verify; a changed message fails.
            verifier.engineUpdate(message, 0, cast(int) message.length - 1);
            assert(!verifier.engineVerify(signature), pair[1]);
        }

        auto rsa = new EngineKeyPairGeneratorSpi(lookup(ServiceType.keyPairGenerator, "RSA"));
        rsa.initialize(1024, null);
        auto keys = rsa.generateKeyPair();
        auto pss = spi("RSASSA-PSS");
        pss.engineInitSign(keys.getPrivate());
        assert(collectMessage(() { pss.engineSign(); }) == "Parameters required for RSASSA-PSS signatures");
        pss.engineSetParameter(new PSSParameterSpec("SHA-256", "MGF1", new MGF1ParameterSpec("SHA-256"), 32, 1));
        pss.engineUpdate(message, 0, cast(int) message.length);
        auto signature = pss.engineSign();
        auto check = spi("PSS");
        check.engineSetParameter(new PSSParameterSpec("SHA-256", "MGF1", new MGF1ParameterSpec("SHA-256"), 32, 1));
        check.engineInitVerify(keys.getPublic());
        check.engineUpdate(message, 0, cast(int) message.length);
        assert(check.engineVerify(signature));

        auto wrong = spi("SHA256withECDSA");
        assert(collectMessage(() { wrong.engineInitSign(keys.getPrivate()); }) == "Unsupported key type: RSA");
    }
}

version (unittest) private string collectMessage(void delegate() @safe call)
{
    try
        call();
    catch (Exception e)
        return e.msg;
    return null;
}
