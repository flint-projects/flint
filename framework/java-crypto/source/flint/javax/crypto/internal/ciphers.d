// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine's `Cipher` implementations over the pinned OpenSSL, with the modes, paddings, parameter rules and messages
of Temurin's SunJCE:
- AES in ECB, CBC, CTR, CFB (CFB128), CFB8 and OFB (OFB128), with NoPadding or PKCS5Padding, and AES/GCM/NoPadding;
- ChaCha20 (RFC 7539 with a ChaCha20ParameterSpec) and ChaCha20-Poly1305;
- RSA with PKCS1Padding, NoPadding and the OAEP paddings.

AEAD decryption buffers the ciphertext and releases plaintext only from `doFinal`, after the tag verifies, as SunJCE
does. `getParameters` and `init(..., AlgorithmParameters, ...)` use SunJCE's AES, GCM and ChaCha20-Poly1305
parameters once the composition root registers them (D-JDK-19, `flint.javax.crypto.parameters`); OAEP parameters
have no engine yet. Generated IVs and nonces
come from the caller's `SecureRandom`, or the pinned OpenSSL's DRBG.
+/
module flint.javax.crypto.internal.ciphers;

import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.ffi.crypto : CryptoStatus, NativeCipher, NativeKey, PkeyType, RsaPadding;
import flint.java.security.internal.algorithms : Algorithm, Kind, lookup, ServiceType;
import flint.java.security.internal.keys : loadPrivate, loadPublic;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.publickey : PublicKey;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.aeadbadtagexception : AEADBadTagException;
import flint.javax.crypto.badpaddingexception : BadPaddingException;
import flint.javax.crypto.cipherspi : CipherSpi;
import flint.javax.crypto.illegalblocksizeexception : IllegalBlockSizeException;
import flint.javax.crypto.nosuchpaddingexception : NoSuchPaddingException;
import flint.javax.crypto.secretkey : SecretKey;
import flint.javax.crypto.shortbufferexception : ShortBufferException;

@safe:

private enum encryptMode = 1, decryptMode = 2, wrapMode = 3, unwrapMode = 4;

/// The `CipherSpi` of a `Kind.aes`, `aesGcm`, `chacha20`, `chacha20Poly1305` or `rsaCipher` table row.
final class EngineCipherSpi : CipherSpi
{
    private immutable(Algorithm)* entry;
    private string mode; // upper case: ECB, CBC, CTR, CFB, CFB8, OFB, GCM, NONE
    private bool padded; // PKCS5Padding (AES) or PKCS1Padding (RSA)
    private RsaPadding rsaPadding = RsaPadding.pkcs1;
    private string oaepDigest = "SHA1"; // OpenSSL names
    private string mgf1Digest = "SHA1";
    private byte[] oaepLabel;
    private NativeCipher cipher;
    private int opmode;
    private byte[] keyBytes;
    private byte[] iv;
    private int tagLength = 16; // bytes
    private int counter; // ChaCha20's initial block counter
    private bool started;
    private bool dataStarted; // AEAD: no more AAD once data flows
    private bool reuseBlocked; // GCM: a finished encryption needs a new IV
    private long inFlight; // block modes: bytes taken and not yet returned
    private byte[] pending; // AEAD decryption and RSA: buffered input
    private Key rsaKey;

    this(immutable(Algorithm)* entry) pure nothrow
    {
        this.entry = entry;
        switch (entry.kind) with (Kind)
        {
        case aes:
            // A fixed row ("AES_128/CBC/NoPadding") names its mode; the generic "AES" defaults to ECB/PKCS5Padding.
            const slash = indexOf(entry.name, '/');
            if (slash < 0)
            {
                mode = "ECB";
                padded = true;
            }
            else
                mode = entry.name[slash + 1 .. slash + 1 + indexOf(entry.name[slash + 1 .. $], '/')];
            break;
        case aesGcm:
            mode = "GCM";
            break;
        case chacha20, chacha20Poly1305:
            mode = "NONE";
            break;
        case rsaCipher:
            mode = "ECB";
            padded = true;
            break;
        default:
            assert(0, "not a cipher");
        }
    }

    protected override void engineSetMode(string requested)
    {
        const upper = toUpper(requested);
        switch (entry.kind) with (Kind)
        {
        case aes:
            setAesMode(upper, requested);
            return;
        case aesGcm:
            if (upper != "GCM")
                throw new NoSuchAlgorithmException("Mode must be GCM");
            return;
        case chacha20, chacha20Poly1305:
            if (upper != "NONE")
                throw new NoSuchAlgorithmException("Mode must be None");
            return;
        case rsaCipher:
            if (upper != "ECB" && upper != "NONE")
                throw new NoSuchAlgorithmException("Unsupported mode " ~ requested);
            return;
        default:
            assert(0, "not a cipher");
        }
    }

    // An AES cipher: a full transformation fixes its mode, a bare "AES" takes one of SunJCE's modes.
    private void setAesMode(string upper, string requested)
    {
        if (indexOf(entry.name, '/') >= 0)
        {
            if (upper != mode)
                throw new NoSuchAlgorithmException("Cipher mode: " ~ requested ~ " not found");
            return;
        }
        switch (upper)
        {
        case "ECB", "CBC", "CTR", "CFB", "CFB8", "OFB":
            mode = upper;
            return;
        case "CFB128":
            mode = "CFB";
            return;
        case "OFB128":
            mode = "OFB";
            return;
        default:
            throw new NoSuchAlgorithmException("Cipher mode: " ~ requested ~ " not found");
        }
    }

    protected override void engineSetPadding(string requested)
    {
        const upper = toUpper(requested);
        if (entry.kind == Kind.rsaCipher)
        {
            setRsaPadding(upper, requested);
            return;
        }
        if (entry.kind == Kind.aes && indexOf(entry.name, '/') < 0)
        {
            if (upper == "NOPADDING")
                padded = false;
            else if (upper == "PKCS5PADDING")
                padded = true;
            else
                throw new NoSuchPaddingException("Padding: " ~ requested ~ " not implemented");
            return;
        }
        if (upper != "NOPADDING")
            throw new NoSuchPaddingException("Padding: " ~ requested ~ " not implemented");
    }

    // RSA paddings: none, PKCS#1 v1.5, and OAEP over a digest SunJCE accepts (not MD5 or SHA-3).
    private void setRsaPadding(string upper, string requested)
    {
        if (upper == "NOPADDING")
            rsaPadding = RsaPadding.none;
        else if (upper == "PKCS1PADDING")
            rsaPadding = RsaPadding.pkcs1;
        else if (upper == "OAEPPADDING")
        {
            rsaPadding = RsaPadding.oaep;
            oaepDigest = "SHA1";
        }
        else if (upper.length > 22 && upper[0 .. 8] == "OAEPWITH" && upper[$ - 14 .. $] == "ANDMGF1PADDING")
        {
            auto md = lookup(ServiceType.messageDigest, requested[8 .. $ - 14]);
            const sha3 = md !is null && md.nativeName.length > 4 && md.nativeName[0 .. 4] == "SHA3";
            if (md is null || md.nativeName == "MD5" || sha3)
                throw new NoSuchPaddingException("Padding " ~ requested ~ " not supported");
            rsaPadding = RsaPadding.oaep;
            oaepDigest = md.nativeName;
            mgf1Digest = "SHA1"; // SunJCE's OAEPWith<digest>AndMGF1Padding keeps MGF1 over SHA-1
        }
        else
            throw new NoSuchPaddingException("Padding " ~ requested ~ " not supported");
    }

    protected override int engineGetBlockSize()
    {
        return entry.kind == Kind.aes || entry.kind == Kind.aesGcm ? 16 : 0;
    }

    protected override int engineGetOutputSize(int inputLen)
    {
        if (entry.kind == Kind.rsaCipher)
            return rsaSize();
        const total = inFlight + pending.length + (inputLen > 0 ? inputLen : 0);
        long size = total;
        if (entry.kind == Kind.aesGcm || entry.kind == Kind.chacha20Poly1305)
            size = opmode == decryptMode || opmode == unwrapMode ? total - tagLength : total + tagLength;
        else if (padded && (opmode == encryptMode || opmode == wrapMode))
            size = (total / 16 + 1) * 16;
        return size < 0 ? 0 : size > int.max ? int.max : cast(int) size;
    }

    protected override byte[] engineGetIV()
    {
        return iv is null ? null : iv.dup;
    }

    /// SunJCE's parameters: "AES" with the IV for every mode but ECB, "GCM" with the IV and tag length,
    /// "ChaCha20-Poly1305" with the nonce; null for ECB, ChaCha20 and RSA (OAEP parameters have no engine yet), and
    /// null for every cipher until the composition root registers the parameters engine (D-JDK-19). Before an IV
    /// exists, as SunJCE does, a random one is made for the result and not kept.
    protected override AlgorithmParameters engineGetParameters()
    {
        import flint.java.security.internal.parameters : parametersEngine;

        auto engine = parametersEngine();
        if (engine is null)
            return null;
        switch (entry.kind) with (Kind)
        {
        case aes:
            return mode == "ECB" ? null : engine.parametersOf(ivParameters, iv !is null ? iv.dup
                    : randomBytes(16, null), 0);
        case aesGcm:
            return engine.parametersOf(gcmParameters, iv !is null ? iv.dup : randomBytes(12, null), tagLength * 8);
        case chacha20Poly1305:
            return engine.parametersOf(chacha20Poly1305Parameters, iv !is null ? iv.dup : randomBytes(12, null), 0);
        default:
            return null;
        }
    }

    protected override void engineInit(int opmode, Key key, SecureRandom random)
    {
        try
            engineInit(opmode, key, cast(AlgorithmParameterSpec) null, random);
        catch (InvalidAlgorithmParameterException e)
            throw new InvalidKeyException(e.msg, e);
    }

    /// SunJCE's `init(..., AlgorithmParameters, ...)`: the parameter spec the cipher takes, read from `params`.
    protected override void engineInit(int opmode, Key key, AlgorithmParameters params, SecureRandom random)
    {
        if (params is null)
            return engineInit(opmode, key, cast(AlgorithmParameterSpec) null, random);
        engineInit(opmode, key, specOf(params), random);
    }

    // The spec `params.getParameterSpec(...)` gives the cipher, or Java's InvalidAlgorithmParameterException. The
    // AES, GCM and ChaCha20-Poly1305 parameters exist only once their engine is registered (D-JDK-19), which reads
    // them; other parameters fail as SunJCE's ciphers fail them.
    private AlgorithmParameterSpec specOf(AlgorithmParameters params)
    {
        import flint.java.security.internal.parameters : parametersEngine;
        import flint.java.security.spec.invalidparameterspecexception : InvalidParameterSpecException;

        if (entry.kind == Kind.chacha20)
            throw new InvalidAlgorithmParameterException("AlgorithmParameters not supported");
        if (entry.kind == Kind.rsaCipher)
            throw new InvalidAlgorithmParameterException("Wrong parameter",
                    new InvalidParameterSpecException("Inappropriate parameter specification"));
        if (entry.kind == Kind.chacha20Poly1305 && !equalsIgnoreCase(params.getAlgorithm(), "ChaCha20-Poly1305"))
            throw new InvalidAlgorithmParameterException("Invalid parameter type: " ~ params.getAlgorithm());
        if (auto engine = parametersEngine())
            return engine.specOf(entry.kind, params);
        if (entry.kind == Kind.aesGcm)
            throw new InvalidAlgorithmParameterException(
                    new InvalidParameterSpecException("Inappropriate parameter specification"));
        throw new InvalidAlgorithmParameterException("Wrong parameter type: IV expected");
    }

    protected override void engineInit(int opmode, Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        this.opmode = opmode;
        started = false;
        dataStarted = false;
        inFlight = 0;
        pending = null;
        if (entry.kind == Kind.rsaCipher)
            return initRsa(key, params);
        auto secret = cast(SecretKey) key;
        if (secret is null)
            throw new InvalidKeyException(key is null ? "Key missing" : "Unsupported key type");
        auto bytes = secret.getEncoded();
        if (bytes is null)
            throw new InvalidKeyException("Key encoding is null");
        checkKey(secret.getAlgorithm(), bytes);
        const decrypting = opmode == decryptMode || opmode == unwrapMode;
        if (entry.kind == Kind.aes)
            initAesParameters(params, decrypting, random);
        else if (entry.kind == Kind.aesGcm)
            initGcmParameters(params, decrypting, random);
        else if (entry.kind == Kind.chacha20)
            initChaChaParameters(params);
        else
            initChaChaPolyParameters(params, decrypting, random, bytes);
        keyBytes = bytes;
        reuseBlocked = false;
        start();
    }

    protected override byte[] engineUpdate(byte[] input, int inputOffset, int inputLen)
    {
        auto output = new byte[engineGetOutputSize(inputLen) + 32];
        const written = update(input[inputOffset .. inputOffset + inputLen], output);
        return output[0 .. written];
    }

    protected override int engineUpdate(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset)
    {
        auto staged = engineUpdate(input, inputOffset, inputLen);
        if (cast(long) output.length - outputOffset < staged.length)
        {
            staged[] = 0;
            throw new ShortBufferException("Output buffer too short");
        }
        output[outputOffset .. outputOffset + staged.length] = staged[];
        return cast(int) staged.length;
    }

    protected override byte[] engineDoFinal(byte[] input, int inputOffset, int inputLen)
    {
        if (entry.kind == Kind.rsaCipher)
        {
            update(input[inputOffset .. inputOffset + inputLen], null);
            return finishRsa();
        }
        auto output = new byte[engineGetOutputSize(inputLen) + 48];
        size_t written = update(input[inputOffset .. inputOffset + inputLen], output);
        written += finish(output[written .. $]);
        return output[0 .. written];
    }

    protected override int engineDoFinal(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset)
    {
        if (cast(long) output.length - outputOffset < engineGetOutputSize(inputLen)
                && entry.kind != Kind.rsaCipher && !(opmode == decryptMode
                    && (entry.kind == Kind.aesGcm || entry.kind == Kind.chacha20Poly1305)))
            throw new ShortBufferException("Output buffer too short");
        auto staged = engineDoFinal(input, inputOffset, inputLen);
        if (cast(long) output.length - outputOffset < staged.length)
        {
            staged[] = 0;
            throw new ShortBufferException("Output buffer too short");
        }
        output[outputOffset .. outputOffset + staged.length] = staged[];
        return cast(int) staged.length;
    }

    /// `engineUpdateAAD`: CipherSpi's translated default is refused by the oracle-gated emit (a byte[] parameter),
    /// so Cipher calls the engine directly.
    void updateAad(byte[] src, int offset, int len)
    {
        if (entry.kind != Kind.aesGcm && entry.kind != Kind.chacha20Poly1305)
            throw new IllegalStateException("AAD is only supported by AEAD ciphers");
        if (dataStarted)
            throw new IllegalStateException("Update has been called; no more AAD data");
        checkReuse();
        if (cipher.aad(cast(const(ubyte)[]) src[offset .. offset + len]) != CryptoStatus.ok)
            throw new ProviderException("OpenSSL AAD update failed");
    }

    /// `engineWrap`, called directly by Cipher (see `updateAad`).
    byte[] wrapKey(Key key)
    {
        auto encoded = key is null ? null : key.getEncoded();
        if (encoded is null || encoded.length == 0)
            throw new InvalidKeyException("Cannot get an encoding of the key to be wrapped");
        scope (exit)
            encoded[] = 0;
        return engineDoFinal(encoded, 0, cast(int) encoded.length);
    }

    /// `engineUnwrap`, called directly by Cipher (see `updateAad`).
    Key unwrapKey(byte[] wrappedKey, string wrappedKeyAlgorithm, int wrappedKeyType)
    {
        import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

        byte[] encoded;
        try
            encoded = engineDoFinal(wrappedKey, 0, cast(int) wrappedKey.length);
        catch (BadPaddingException e)
            throw new InvalidKeyException("The wrapped key is not padded correctly", e);
        catch (IllegalBlockSizeException e)
            throw new InvalidKeyException("The wrapped key does not have the correct length", e);
        scope (exit)
            encoded[] = 0;
        if (wrappedKeyType != 3)
            throw new NoSuchAlgorithmException("Only secret keys can be unwrapped");
        return new SecretKeySpec(encoded, wrappedKeyAlgorithm);
    }

    protected override int engineGetKeySize(Key key)
    {
        if (entry.kind == Kind.rsaCipher)
        {
            NativeKey native;
            if (!(loadPublic(key, native) || loadPrivate(key, native)))
                throw new InvalidKeyException("Unsupported key");
            return native.bits();
        }
        auto encoded = key is null ? null : key.getEncoded();
        if (encoded is null)
            throw new InvalidKeyException("Key encoding is null");
        return cast(int) encoded.length * 8;
    }

    // The OpenSSL cipher this row and key length select.
    private string opensslName() const pure nothrow
    {
        switch (entry.kind)
        {
        case Kind.chacha20:
            return "ChaCha20";
        case Kind.chacha20Poly1305:
            return "ChaCha20-Poly1305";
        default:
            const bits = keyBytes.length == 16 ? "128" : keyBytes.length == 24 ? "192" : "256";
            return "AES-" ~ bits ~ "-" ~ mode;
        }
    }

    private void start()
    {
        ubyte[16] chachaIv;
        const(ubyte)[] ivBytes = cast(const(ubyte)[]) iv;
        if (entry.kind == Kind.chacha20)
        {
            // OpenSSL's ChaCha20 IV is the 32-bit little-endian block counter, then the 96-bit nonce.
            foreach (index; 0 .. 4)
                chachaIv[index] = cast(ubyte)(cast(uint) counter >> (8 * index));
            chachaIv[4 .. 16] = cast(const(ubyte)[]) iv[0 .. 12];
            ivBytes = chachaIv[];
        }
        const status = cipher.start(opensslName(), opmode == encryptMode || opmode == wrapMode,
                cast(const(ubyte)[]) keyBytes, ivBytes, padded);
        if (status == CryptoStatus.invalidKey)
            throw new InvalidKeyException("Invalid key length: " ~ decimal(keyBytes.length) ~ " bytes");
        if (status != CryptoStatus.ok)
            throw new ProviderException("OpenSSL cipher initialization failed");
        started = true;
        dataStarted = false;
        inFlight = 0;
        pending = null;
    }

    private void checkReuse()
    {
        if (reuseBlocked)
            throw new IllegalStateException("Cannot reuse iv for GCM encryption");
    }

    private bool aeadDecrypting() const pure nothrow @nogc
    {
        return (entry.kind == Kind.aesGcm || entry.kind == Kind.chacha20Poly1305)
            && (opmode == decryptMode || opmode == unwrapMode);
    }

    // Feeds input; returns the bytes written to output (nothing while AEAD decryption or RSA buffers).
    private size_t update(scope const(byte)[] input, scope byte[] output)
    {
        if (entry.kind == Kind.rsaCipher)
        {
            pending ~= input;
            return 0;
        }
        checkReuse();
        dataStarted = dataStarted || input.length != 0;
        if (aeadDecrypting())
        {
            pending ~= input;
            return 0;
        }
        if (input.length == 0)
            return 0;
        size_t written;
        if (cipher.update(cast(const(ubyte)[]) input, cast(ubyte[]) output, written) != CryptoStatus.ok)
            throw new ProviderException("OpenSSL cipher update failed");
        inFlight += cast(long) input.length - cast(long) written;
        if (inFlight < 0)
            inFlight = 0;
        return written;
    }

    // Finishes the operation into output, then restarts with the same key and IV (except a GCM encryption).
    private size_t finish(scope byte[] output)
    {
        checkReuse();
        size_t written;
        const encrypting = opmode == encryptMode || opmode == wrapMode;
        if (aeadDecrypting())
            return finishAeadDecryption(output);
        const status = cipher.finish(cast(ubyte[]) output, written);
        if (status != CryptoStatus.ok)
        {
            const partial = inFlight % 16 != 0;
            restart();
            if (status == CryptoStatus.badPadding)
            {
                if (partial)
                    throw new IllegalBlockSizeException(
                            "Input length must be multiple of 16 when decrypting with " ~ "padded cipher");
                throw new BadPaddingException("Given final block not properly padded. Such issues can arise if a "
                        ~ "bad key is used during decryption.");
            }
            throw new IllegalBlockSizeException("Input length not multiple of 16 bytes");
        }
        if (encrypting && (entry.kind == Kind.aesGcm || entry.kind == Kind.chacha20Poly1305))
        {
            if (cipher.getTag(cast(ubyte[]) output[written .. written + tagLength]) != CryptoStatus.ok)
                throw new ProviderException("OpenSSL tag retrieval failed");
            written += tagLength;
            if (entry.kind == Kind.aesGcm)
            {
                reuseBlocked = true; // SunJCE refuses a second GCM encryption under one key and IV
                started = false;
                return written;
            }
        }
        restart();
        return written;
    }

    // AEAD decryption: verify the buffered ciphertext's tag, then release the plaintext.
    private size_t finishAeadDecryption(scope byte[] output)
    {
        if (pending.length < tagLength)
        {
            restart();
            throw new AEADBadTagException(
                    "Input data too short to contain an expected tag length of " ~ decimal(tagLength) ~ "bytes");
        }
        const dataLength = pending.length - tagLength;
        if (cipher.setTag(cast(const(ubyte)[]) pending[dataLength .. $]) != CryptoStatus.ok)
            throw new ProviderException("OpenSSL tag setup failed");
        auto plain = new byte[dataLength + 16];
        size_t produced;
        if (dataLength != 0 && cipher.update(cast(const(ubyte)[]) pending[0 .. dataLength],
                cast(ubyte[]) plain, produced) != CryptoStatus.ok)
            throw new ProviderException("OpenSSL cipher update failed");
        size_t last;
        const status = cipher.finish(cast(ubyte[]) plain[produced .. $], last);
        if (status != CryptoStatus.ok)
        {
            plain[] = 0;
            restart();
            throw new AEADBadTagException("Tag mismatch");
        }
        produced += last;
        output[0 .. produced] = plain[0 .. produced];
        plain[] = 0;
        restart();
        return produced;
    }

    private void restart()
    {
        if (entry.kind != Kind.rsaCipher && keyBytes !is null && !reuseBlocked)
            start();
        else
            pending = null;
    }

    // SunJCE's key checks: the key algorithm and, for a fixed-size row, its length.
    private void checkKey(string algorithm, scope const(byte)[] bytes)
    {
        if (entry.kind == Kind.aes || entry.kind == Kind.aesGcm)
        {
            if (!equalsIgnoreCase(algorithm, "AES") && !equalsIgnoreCase(algorithm, "Rijndael"))
                throw new InvalidKeyException("Wrong algorithm: AES or Rijndael required");
            if (bytes.length != 16 && bytes.length != 24 && bytes.length != 32)
                throw new InvalidKeyException("Invalid AES key length: " ~ decimal(bytes.length) ~ " bytes");
            if (entry.nativeName.length != 0 && decimal(bytes.length * 8) != entry.nativeName)
                throw new InvalidKeyException("The key must be " ~ entry.nativeName ~ " bits");
            return;
        }
        if (!equalsIgnoreCase(algorithm, "ChaCha20"))
            throw new InvalidKeyException("Key must be a ChaCha20 key");
        if (bytes.length != 32)
            throw new InvalidKeyException("Key length must be 256 bits");
    }

    private void initAesParameters(AlgorithmParameterSpec params, bool decrypting, SecureRandom random)
    {
        import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;

        if (mode == "ECB")
        {
            if (params !is null)
                throw new InvalidAlgorithmParameterException("ECB mode cannot use IV");
            iv = null;
            return;
        }
        if (params is null)
        {
            if (decrypting)
                throw new InvalidAlgorithmParameterException("Parameters missing");
            iv = randomBytes(16, random);
            return;
        }
        auto spec = cast(IvParameterSpec) params;
        if (spec is null)
            throw new InvalidAlgorithmParameterException("Wrong parameter type: IV expected");
        auto bytes = spec.getIV();
        if (bytes.length != 16)
            throw new InvalidAlgorithmParameterException("Wrong IV length: must be 16 bytes long");
        iv = bytes;
    }

    private void initGcmParameters(AlgorithmParameterSpec params, bool decrypting, SecureRandom random)
    {
        import flint.javax.crypto.spec.gcmparameterspec : GCMParameterSpec;

        if (params is null)
        {
            if (decrypting)
                throw new InvalidAlgorithmParameterException("Parameters missing");
            iv = randomBytes(12, random);
            tagLength = 16;
            return;
        }
        auto spec = cast(GCMParameterSpec) params;
        if (spec is null)
            throw new InvalidAlgorithmParameterException("Unsupported parameter: " ~ typeid(params).name);
        const bits = spec.getTLen();
        if (bits < 96 || bits > 128 || bits % 8 != 0)
            throw new InvalidAlgorithmParameterException(
                    "Unsupported TLen value.  Must be one of " ~ "{128, 120, 112, 104, 96}");
        auto bytes = spec.getIV();
        if (bytes.length == 0)
            throw new InvalidAlgorithmParameterException("IV is empty");
        if (!decrypting && iv !is null && keyBytes !is null && bytes == iv)
            throw new InvalidAlgorithmParameterException("Cannot reuse iv for GCM encryption");
        iv = bytes;
        tagLength = bits / 8;
    }

    private void initChaChaParameters(AlgorithmParameterSpec params)
    {
        import flint.javax.crypto.spec.chacha20parameterspec : ChaCha20ParameterSpec;

        auto spec = cast(ChaCha20ParameterSpec) params;
        if (spec is null)
            throw new InvalidAlgorithmParameterException(params is null ? "ChaCha20 algorithm requires "
                    ~ "ChaCha20ParameterSpec" : "ChaCha20 algorithm requires ChaCha20ParameterSpec");
        iv = spec.getNonce();
        counter = spec.getCounter();
    }

    private void initChaChaPolyParameters(AlgorithmParameterSpec params, bool decrypting,
            SecureRandom random, scope const(byte)[] key)
    {
        import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;

        tagLength = 16;
        if (params is null)
        {
            if (decrypting)
                throw new InvalidAlgorithmParameterException("Parameters missing");
            iv = randomBytes(12, random);
            return;
        }
        auto spec = cast(IvParameterSpec) params;
        if (spec is null)
            throw new InvalidAlgorithmParameterException("ChaCha20-Poly1305 requires IvParameterSpec");
        auto nonce = spec.getIV();
        if (nonce.length != 12)
            throw new InvalidAlgorithmParameterException("ChaCha20-Poly1305 nonce must be 12 bytes in length");
        if (!decrypting && iv !is null && keyBytes == key && nonce == iv)
            throw new InvalidKeyException("Matching key and nonce from previous initialization");
        iv = nonce;
    }

    private void initRsa(Key key, AlgorithmParameterSpec params)
    {
        NativeKey native;
        const encrypting = opmode == encryptMode || opmode == wrapMode;
        const isPrivate = cast(PrivateKey) key !is null;
        const loaded = isPrivate ? loadPrivate(key, native) : cast(PublicKey) key !is null && loadPublic(key, native);
        if (!loaded || (native.type() != PkeyType.rsa))
            throw new InvalidKeyException(key is null ? "Key missing" : "Unsupported key type: " ~ key.getAlgorithm());
        if (!encrypting && !isPrivate)
            throw new InvalidKeyException("Decryption with a public key is not supported");
        oaepLabel = null;
        if (params !is null)
            initOaepParameters(params);
        rsaKey = key;
        started = true;
    }

    // An OAEPParameterSpec: its digest, MGF1 digest and PSpecified label.
    private void initOaepParameters(AlgorithmParameterSpec params)
    {
        import flint.java.security.spec.mgf1parameterspec : MGF1ParameterSpec;
        import flint.javax.crypto.spec.oaepparameterspec : OAEPParameterSpec;
        import flint.javax.crypto.spec.psourcepspecified : PSourcePSpecified;

        auto oaep = cast(OAEPParameterSpec) params;
        if (oaep is null || rsaPadding != RsaPadding.oaep)
            throw new InvalidAlgorithmParameterException("Wrong parameter type: OAEPParameterSpec expected");
        auto md = lookup(ServiceType.messageDigest, oaep.getDigestAlgorithm());
        auto mgf = cast(MGF1ParameterSpec) oaep.getMGFParameters();
        auto mgfMd = mgf is null ? null : lookup(ServiceType.messageDigest, mgf.getDigestAlgorithm());
        if (md is null || mgfMd is null)
            throw new InvalidAlgorithmParameterException("Unsupported OAEP digest or MGF1 parameters");
        auto source = cast(PSourcePSpecified) oaep.getPSource();
        if (source is null)
            throw new InvalidAlgorithmParameterException("Unsupported PSource: only PSpecified");
        oaepDigest = md.nativeName;
        mgf1Digest = mgfMd.nativeName;
        oaepLabel = source.getValue();
    }

    private int rsaSize()
    {
        NativeKey native;
        size_t size;
        if (rsaKey is null || !(cast(PrivateKey) rsaKey !is null ? loadPrivate(rsaKey,
                native) : loadPublic(rsaKey, native)) || native.rsaSize(size) != CryptoStatus.ok)
            return 0;
        return cast(int) size;
    }

    private byte[] finishRsa()
    {
        scope (exit)
            pending = null;
        NativeKey native;
        const isPrivate = cast(PrivateKey) rsaKey !is null;
        if (!(isPrivate ? loadPrivate(rsaKey, native) : loadPublic(rsaKey, native)))
            throw new IllegalStateException("Cipher not initialized");
        size_t size;
        native.rsaSize(size);
        const encrypting = opmode == encryptMode || opmode == wrapMode;
        const limit = rsaPadding == RsaPadding.pkcs1 ? size - 11 : rsaPadding == RsaPadding.oaep
            ? size - 2 - 2 * digestLength(oaepDigest) : size;
        if (pending.length > (encrypting ? limit : size))
            throw new IllegalBlockSizeException("Data must not be longer than " ~ decimal(encrypting
                    ? limit : size) ~ " bytes");
        auto output = new byte[size];
        size_t written;
        const status = native.rsaCrypt(encrypting, rsaPadding, rsaPadding == RsaPadding.oaep
                ? oaepDigest : null, rsaPadding == RsaPadding.oaep ? mgf1Digest : null,
                cast(const(ubyte)[]) oaepLabel, cast(const(ubyte)[]) pending, cast(ubyte[]) output, written);
        if (status == CryptoStatus.badPadding)
            throw new BadPaddingException("Decryption error");
        if (status != CryptoStatus.ok)
            throw new IllegalBlockSizeException("RSA operation failed");
        return output[0 .. written];
    }
}

private byte[] randomBytes(size_t length, SecureRandom random)
{
    auto bytes = new byte[length];
    (random is null ? new SecureRandom() : random).nextBytes(bytes);
    return bytes;
}

private size_t digestLength(string opensslName) pure nothrow @nogc
{
    switch (opensslName)
    {
    case "SHA1":
        return 20;
    case "SHA2-224", "SHA2-512/224":
        return 28;
    case "SHA2-256", "SHA2-512/256":
        return 32;
    case "SHA2-384":
        return 48;
    default:
        return 64;
    }
}

private ptrdiff_t indexOf(scope const(char)[] text, char ch) pure nothrow @nogc
{
    foreach (index, value; text)
        if (value == ch)
            return index;
    return -1;
}

private string toUpper(scope const(char)[] text) pure nothrow
{
    auto upper = new char[text.length];
    foreach (index, ch; text)
        upper[index] = ch >= 'a' && ch <= 'z' ? cast(char)(ch - 32) : ch;
    return upper.idup;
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

private string decimal(size_t value) pure nothrow
{
    import flint.java.lang.integer : Integer;

    return Integer.toString(cast(int) value);
}
