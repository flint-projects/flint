/*
 * Copyright (c) 1997, 2023, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/javax/crypto/Cipher.java.
module flint.javax.crypto.cipher;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.internal.algorithms : Algorithm, attribute, lookup, ProviderId, ServiceType;
import flint.java.security.invalidparameterexception : InvalidParameterException;
import flint.java.security.key : Key;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.provider : Provider;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.cipherspi : CipherSpi;
import flint.javax.crypto.nosuchpaddingexception : NoSuchPaddingException;
import flint.javax.crypto.shortbufferexception : ShortBufferException;

@safe:

/++
A cipher for encryption and decryption: AES (ECB, CBC, CTR, CFB, CFB8, OFB, GCM), ChaCha20, ChaCha20-Poly1305 and
RSA with the transformation names of Temurin's SunJCE, computed by the pinned OpenSSL.

A transformation resolves as Java's does: "algorithm/mode/padding", then "algorithm/mode", "algorithm//padding" and
"algorithm", each checked against the service's SupportedModes and SupportedPaddings. Flint's services come from a
build-time table, so there is no provider failover. `getParameters()` gives SunJCE's AES, GCM and ChaCha20-Poly1305
parameters; an OAEP cipher's are null (no OAEP parameters engine yet). The JCE crypto-policy permission checks have no
Flint counterpart.
+/
class Cipher
{
    /// Constant used to initialize the cipher to encryption mode.
    enum int ENCRYPT_MODE = 1;
    /// Constant used to initialize the cipher to decryption mode.
    enum int DECRYPT_MODE = 2;
    /// Constant used to initialize the cipher to key-wrapping mode.
    enum int WRAP_MODE = 3;
    /// Constant used to initialize the cipher to key-unwrapping mode.
    enum int UNWRAP_MODE = 4;
    /// Constant used to indicate the to-be-unwrapped key is a public key.
    enum int PUBLIC_KEY = 1;
    /// Constant used to indicate the to-be-unwrapped key is a private key.
    enum int PRIVATE_KEY = 2;
    /// Constant used to indicate the to-be-unwrapped key is a secret key.
    enum int SECRET_KEY = 3;

    private Provider provider;
    private CipherSpi spi;
    private string transformation;
    private bool initialized;
    private int opmode;

    /// Creates a `Cipher` object from a provider implementation.
    protected this(CipherSpi cipherSpi, Provider provider, string transformation) pure nothrow @nogc
    {
        this.spi = cipherSpi;
        this.provider = provider;
        this.transformation = transformation;
    }

    /// A `Cipher` object that implements the transformation, from the most preferred provider that supports it.
    static Cipher getInstance(string transformation)
    {
        if (transformation.length == 0)
            throw new NoSuchAlgorithmException("Null or empty transformation");
        auto parts = tokenize(transformation);
        foreach (candidate; candidates(parts))
        {
            auto entry = lookup(ServiceType.cipher, candidate.name);
            if (entry is null || !candidate.supports(*entry))
                continue;
            try
                return create(entry, Provider.installed(entry.provider), transformation, candidate);
            catch (Exception e)
                throw new NoSuchAlgorithmException("Cannot find any provider supporting " ~ transformation, e);
        }
        throw new NoSuchAlgorithmException("Cannot find any provider supporting " ~ transformation);
    }

    /// A `Cipher` object from the named provider.
    static Cipher getInstance(string transformation, string provider)
    {
        import flint.java.security.nosuchproviderexception : NoSuchProviderException;

        if (transformation.length == 0)
            throw new NoSuchAlgorithmException("Null or empty transformation");
        if (provider.length == 0)
            throw new IllegalArgumentException("Missing provider");
        auto installed = Provider.installed(provider);
        if (installed is null)
            throw new NoSuchProviderException("No such provider: " ~ provider);
        return getInstance(transformation, installed);
    }

    /// A `Cipher` object from the specified provider object.
    static Cipher getInstance(string transformation, Provider provider)
    {
        if (transformation.length == 0)
            throw new NoSuchAlgorithmException("Null or empty transformation");
        if (provider is null)
            throw new IllegalArgumentException("Missing provider");
        auto parts = tokenize(transformation);
        ProviderId id;
        const installed = provider.installedId(id);
        string paddingError;
        Exception failure;
        foreach (candidate; candidates(parts))
        {
            auto entry = installed ? lookup(ServiceType.cipher, id, candidate.name) : null;
            if (entry is null)
                continue;
            if (!candidate.supportsMode(*entry))
                continue;
            if (!candidate.supportsPadding(*entry))
            {
                paddingError = candidate.padding;
                continue;
            }
            try
                return create(entry, provider, transformation, candidate);
            catch (Exception e)
                failure = e;
        }
        if (auto padding = cast(NoSuchPaddingException) failure)
            throw padding;
        if (paddingError !is null)
            throw new NoSuchPaddingException("Padding not supported: " ~ paddingError);
        throw new NoSuchAlgorithmException("No such algorithm: " ~ transformation, failure);
    }

    /// The provider of this `Cipher` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return provider;
    }

    /// The transformation this `Cipher` object was created with.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return transformation;
    }

    /// The block size in bytes, or 0 for a stream cipher or RSA.
    final int getBlockSize()
    {
        return SpiAccess.blockSize(spi);
    }

    /// The length in bytes an output buffer needs for the next `update` or `doFinal` with `inputLen` more bytes.
    final int getOutputSize(int inputLen)
    {
        if (!initialized)
            throw new IllegalStateException("Cipher not initialized");
        if (inputLen < 0)
            throw new IllegalArgumentException("Input size must be equal to " ~ "or greater than zero");
        return SpiAccess.outputSize(spi, inputLen);
    }

    /// The initialization vector, or null when the cipher has none.
    final byte[] getIV()
    {
        return SpiAccess.iv(spi);
    }

    /// The parameters this cipher uses, as SunJCE's: null for ECB, ChaCha20 and RSA (OAEP included, for now).
    final AlgorithmParameters getParameters()
    {
        return SpiAccess.parameters(spi);
    }

    /// Initializes this cipher with a key.
    final void init(int opmode, Key key)
    {
        init(opmode, key, cast(SecureRandom) null);
    }

    /// Initializes this cipher with a key and a source of randomness.
    final void init(int opmode, Key key, SecureRandom random)
    {
        initialized = false;
        checkOpmode(opmode);
        SpiAccess.initialize(spi, opmode, key, random);
        initialized = true;
        this.opmode = opmode;
    }

    /// Initializes this cipher with a key and a set of algorithm parameters.
    final void init(int opmode, Key key, AlgorithmParameterSpec params)
    {
        init(opmode, key, params, null);
    }

    /// Initializes this cipher with a key, a set of algorithm parameters and a source of randomness.
    final void init(int opmode, Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        initialized = false;
        checkOpmode(opmode);
        SpiAccess.initialize(spi, opmode, key, params, random);
        initialized = true;
        this.opmode = opmode;
    }

    /// Initializes this cipher with a key and algorithm parameters; only null parameters are supported yet.
    final void init(int opmode, Key key, AlgorithmParameters params)
    {
        init(opmode, key, params, null);
    }

    /// ditto
    final void init(int opmode, Key key, AlgorithmParameters params, SecureRandom random)
    {
        initialized = false;
        checkOpmode(opmode);
        SpiAccess.initialize(spi, opmode, key, params, random);
        initialized = true;
        this.opmode = opmode;
    }

    /// Continues a multiple-part operation; null when the input is empty.
    final byte[] update(byte[] input)
    {
        checkCipherState();
        if (input is null)
            throw new IllegalArgumentException("Null input buffer");
        if (input.length == 0)
            return null;
        return SpiAccess.update(spi, input, 0, cast(int) input.length);
    }

    /// ditto, for `inputLen` bytes from `inputOffset`.
    final byte[] update(byte[] input, int inputOffset, int inputLen)
    {
        checkCipherState();
        if (input is null || inputOffset < 0 || inputLen > cast(long) input.length - inputOffset || inputLen < 0)
            throw new IllegalArgumentException("Bad arguments");
        if (inputLen == 0)
            return null;
        return SpiAccess.update(spi, input, inputOffset, inputLen);
    }

    /// ditto, writing the result into `output`; returns the number of bytes written.
    final int update(byte[] input, int inputOffset, int inputLen, byte[] output)
    {
        return update(input, inputOffset, inputLen, output, 0);
    }

    /// ditto, writing the result into `output` from `outputOffset`.
    final int update(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset)
    {
        checkCipherState();
        if (input is null || inputOffset < 0 || inputLen > cast(long) input.length - inputOffset
                || inputLen < 0 || outputOffset < 0)
            throw new IllegalArgumentException("Bad arguments");
        return SpiAccess.update(spi, input, inputOffset, inputLen, output is null ? [] : output, outputOffset);
    }

    /// ditto, from the remaining bytes of `input` into `output`.
    final int update(ByteBuffer input, ByteBuffer output)
    {
        checkCipherState();
        if (input is null || output is null)
            throw new IllegalArgumentException("Buffers must not be null");
        if (input is output)
            throw new IllegalArgumentException(
                    "Input and output buffers must " ~ "not be the same object, consider using buffer.duplicate()");
        auto bytes = new byte[input.remaining()];
        input.get(bytes);
        auto result = bytes.length == 0 ? null : SpiAccess.update(spi, bytes, 0, cast(int) bytes.length);
        if (result.length > output.remaining())
            throw new ShortBufferException("Output buffer too short");
        output.put(result);
        return cast(int) result.length;
    }

    /// Finishes a multiple-part operation; the cipher returns to the state after `init`.
    final byte[] doFinal()
    {
        checkCipherState();
        return SpiAccess.doFinal(spi, [], 0, 0);
    }

    /// ditto, writing the result into `output` from `outputOffset`.
    final int doFinal(byte[] output, int outputOffset)
    {
        checkCipherState();
        if (output is null || outputOffset < 0)
            throw new IllegalArgumentException("Bad arguments");
        return SpiAccess.doFinal(spi, [], 0, 0, output, outputOffset);
    }

    /// Processes `input` and finishes the operation.
    final byte[] doFinal(byte[] input)
    {
        checkCipherState();
        if (input is null)
            throw new IllegalArgumentException("Null input buffer");
        return SpiAccess.doFinal(spi, input, 0, cast(int) input.length);
    }

    /// ditto, for `inputLen` bytes from `inputOffset`.
    final byte[] doFinal(byte[] input, int inputOffset, int inputLen)
    {
        checkCipherState();
        if (input is null || inputOffset < 0 || inputLen > cast(long) input.length - inputOffset || inputLen < 0)
            throw new IllegalArgumentException("Bad arguments");
        return SpiAccess.doFinal(spi, input, inputOffset, inputLen);
    }

    /// ditto, writing the result into `output`.
    final int doFinal(byte[] input, int inputOffset, int inputLen, byte[] output)
    {
        return doFinal(input, inputOffset, inputLen, output, 0);
    }

    /// ditto, writing the result into `output` from `outputOffset`.
    final int doFinal(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset)
    {
        checkCipherState();
        if (input is null || inputOffset < 0 || inputLen > cast(long) input.length - inputOffset
                || inputLen < 0 || outputOffset < 0)
            throw new IllegalArgumentException("Bad arguments");
        return SpiAccess.doFinal(spi, input, inputOffset, inputLen, output is null ? [] : output, outputOffset);
    }

    /// ditto, from the remaining bytes of `input` into `output`.
    final int doFinal(ByteBuffer input, ByteBuffer output)
    {
        checkCipherState();
        if (input is null || output is null)
            throw new IllegalArgumentException("Buffers must not be null");
        if (input is output)
            throw new IllegalArgumentException(
                    "Input and output buffers must " ~ "not be the same object, consider using buffer.duplicate()");
        auto bytes = new byte[input.remaining()];
        input.get(bytes);
        auto result = SpiAccess.doFinal(spi, bytes, 0, cast(int) bytes.length);
        if (result.length > output.remaining())
            throw new ShortBufferException("Output buffer too short");
        output.put(result);
        return cast(int) result.length;
    }

    /// Wraps a key.
    final byte[] wrap(Key key)
    {
        if (!initialized)
            throw new IllegalStateException("Cipher not initialized");
        if (opmode != WRAP_MODE)
            throw new IllegalStateException("Cipher not initialized " ~ "for wrapping keys");
        return SpiAccess.wrap(spi, key);
    }

    /// Unwraps a previously wrapped secret key.
    final Key unwrap(byte[] wrappedKey, string wrappedKeyAlgorithm, int wrappedKeyType)
    {
        if (!initialized)
            throw new IllegalStateException("Cipher not initialized");
        if (opmode != UNWRAP_MODE)
            throw new IllegalStateException("Cipher not initialized " ~ "for unwrapping keys");
        if (wrappedKeyType != SECRET_KEY && wrappedKeyType != PRIVATE_KEY && wrappedKeyType != PUBLIC_KEY)
            throw new InvalidParameterException("Invalid key type");
        return SpiAccess.unwrap(spi, wrappedKey, wrappedKeyAlgorithm, wrappedKeyType);
    }

    /// Continues a multi-part update of the Additional Authentication Data (AEAD ciphers).
    final void updateAAD(byte[] src)
    {
        if (src is null)
            throw new IllegalArgumentException("src buffer is null");
        updateAAD(src, 0, cast(int) src.length);
    }

    /// ditto, for `len` bytes from `offset`.
    final void updateAAD(byte[] src, int offset, int len)
    {
        checkCipherState();
        if (src is null || offset < 0 || len < 0 || len > cast(long) src.length - offset)
            throw new IllegalArgumentException("Bad arguments");
        if (len == 0)
            return;
        SpiAccess.updateAAD(spi, src, offset, len);
    }

    /// A string with the transformation, the provider and the initialization state.
    override string toString()
    {
        import flint.java.lang.integer : Integer;

        string mode = "";
        switch (opmode)
        {
        case 0:
            break;
        case ENCRYPT_MODE:
            mode = "encryption";
            break;
        case DECRYPT_MODE:
            mode = "decryption";
            break;
        case WRAP_MODE:
            mode = "key wrapping";
            break;
        case UNWRAP_MODE:
            mode = "key unwrapping";
            break;
        default:
            mode = "error:" ~ Integer.toString(opmode);
        }
        return "Cipher." ~ transformation ~ ", mode: " ~ mode ~ ", algorithm from: " ~ (provider is null
                ? "(no provider)" : provider.getName());
    }

    private void checkCipherState()
    {
        if (!initialized)
            throw new IllegalStateException("Cipher not initialized");
        if (opmode != ENCRYPT_MODE && opmode != DECRYPT_MODE)
            throw new IllegalStateException("Cipher not initialized " ~ "for encryption/decryption");
    }

    private static void checkOpmode(int opmode)
    {
        if (opmode < ENCRYPT_MODE || opmode > UNWRAP_MODE)
            throw new InvalidParameterException("Invalid operation mode");
    }

    private static Cipher create(immutable(Algorithm)* entry, Provider provider,
            string transformation, Transform candidate)
    {
        import flint.javax.crypto.internal.ciphers : EngineCipherSpi;

        auto spi = new EngineCipherSpi(entry);
        if (candidate.mode !is null)
            SpiAccess.setMode(spi, candidate.mode);
        if (candidate.padding !is null)
            SpiAccess.setPadding(spi, candidate.padding);
        return new Cipher(spi, provider, transformation);
    }
}

// One lookup of a transformation: the service name to find, and the mode and padding the service must then accept.
private struct Transform
{
    string name;
    string mode; // null: the service name fixes it, or the transformation leaves the default
    string padding;

    // Cipher.Transform.supportsModePadding: an attribute that is present must list the mode (padding).
    bool supports(ref immutable Algorithm entry) const
    {
        return supportsMode(entry) && supportsPadding(entry);
    }

    bool supportsMode(ref immutable Algorithm entry) const
    {
        return mode is null || listed(attribute(entry, "SupportedModes"), mode);
    }

    bool supportsPadding(ref immutable Algorithm entry) const
    {
        return padding is null || listed(attribute(entry, "SupportedPaddings"), padding);
    }
}

// Whether a "A|B|C" attribute value lists `value`, ignoring case; an absent attribute may support it.
private bool listed(string values, scope const(char)[] value) pure nothrow @nogc
{
    if (values is null)
        return true;
    size_t start;
    foreach (index; 0 .. values.length + 1)
    {
        if (index == values.length || values[index] == '|')
        {
            if (equalsIgnoreCase(values[start .. index], value))
                return true;
            start = index + 1;
        }
    }
    return false;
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

// Cipher.tokenizeTransformation: the algorithm, or the algorithm, mode and padding, with Java's messages.
private string[] tokenize(string transformation)
{
    enum notSpecified = "Invalid transformation: algorithm not specified-";
    // An algorithm with a "/" in its name ("SHA-512/224") is skipped before splitting.
    const first = slashAfter(transformation, truncatedNameEnd(transformation));
    if (first < 0)
    {
        auto algorithm = trim(transformation);
        if (algorithm.length == 0)
            throw new NoSuchAlgorithmException(notSpecified ~ transformation);
        return [algorithm];
    }
    auto algorithm = trim(transformation[0 .. first]);
    if (algorithm.length == 0)
        throw new NoSuchAlgorithmException(notSpecified ~ transformation);
    const second = slashAfter(transformation, first + 1);
    if (second < 0)
        throw new NoSuchAlgorithmException("Invalid transformation format:" ~ transformation);
    auto mode = trim(transformation[first + 1 .. second]);
    auto padding = trim(transformation[second + 1 .. $]);
    if (mode.length == 0 || padding.length == 0)
        throw new NoSuchAlgorithmException("Invalid transformation: missing mode and/or padding-" ~ transformation);
    return [algorithm, mode, padding];
}

// The end of a "SHA-512/2" prefix in the transformation (ignoring case), or 0.
private size_t truncatedNameEnd(string transformation) pure nothrow @nogc
{
    enum truncated = "SHA-512/2";
    if (transformation.length < truncated.length)
        return 0;
    foreach (index; 0 .. transformation.length - truncated.length + 1)
        if (equalsIgnoreCase(transformation[index .. index + truncated.length], truncated))
            return index + truncated.length;
    return 0;
}

// The index of the first '/' at or after from, or -1.
private ptrdiff_t slashAfter(string text, size_t from) pure nothrow @nogc
{
    foreach (index; from .. text.length)
        if (text[index] == '/')
            return index;
    return -1;
}

// String.trim: drops leading and trailing characters <= U+0020.
private string trim(string text) pure nothrow @nogc
{
    size_t start;
    size_t end = text.length;
    while (start < end && cast(ubyte) text[start] <= 0x20)
        start++;
    while (end > start && cast(ubyte) text[end - 1] <= 0x20)
        end--;
    return text[start .. end];
}

// Cipher.getTransforms: the lookups for a tokenized transformation, most specific first.
private Transform[] candidates(string[] parts) pure nothrow
{
    if (parts.length == 1)
        return [Transform(parts[0], null, null)];
    return [
        Transform(parts[0] ~ "/" ~ parts[1] ~ "/" ~ parts[2], null, null),
        Transform(parts[0] ~ "/" ~ parts[1], null, parts[2]),
        Transform(parts[0] ~ "//" ~ parts[2], parts[1], null), Transform(parts[0], parts[1], parts[2]),
    ];
}

// CipherSpi's engine methods are protected, and D's protected has no package access: Cipher reaches them through a
// subclass's static members, as Java's javax.crypto package does.
private abstract class SpiAccess : CipherSpi
{
    static void setMode(CipherSpi spi, string mode)
    {
        spi.engineSetMode(mode);
    }

    static void setPadding(CipherSpi spi, string padding)
    {
        spi.engineSetPadding(padding);
    }

    static int blockSize(CipherSpi spi)
    {
        return spi.engineGetBlockSize();
    }

    static int outputSize(CipherSpi spi, int inputLen)
    {
        return spi.engineGetOutputSize(inputLen);
    }

    static byte[] iv(CipherSpi spi)
    {
        return spi.engineGetIV();
    }

    static AlgorithmParameters parameters(CipherSpi spi)
    {
        return spi.engineGetParameters();
    }

    static void initialize(CipherSpi spi, int opmode, Key key, SecureRandom random)
    {
        spi.engineInit(opmode, key, random);
    }

    static void initialize(CipherSpi spi, int opmode, Key key, AlgorithmParameterSpec params, SecureRandom random)
    {
        spi.engineInit(opmode, key, params, random);
    }

    static void initialize(CipherSpi spi, int opmode, Key key, AlgorithmParameters params, SecureRandom random)
    {
        spi.engineInit(opmode, key, params, random);
    }

    static byte[] update(CipherSpi spi, byte[] input, int offset, int length)
    {
        return spi.engineUpdate(input, offset, length);
    }

    static int update(CipherSpi spi, byte[] input, int offset, int length, byte[] output, int outputOffset)
    {
        return spi.engineUpdate(input, offset, length, output, outputOffset);
    }

    static byte[] doFinal(CipherSpi spi, byte[] input, int offset, int length)
    {
        return spi.engineDoFinal(input, offset, length);
    }

    static int doFinal(CipherSpi spi, byte[] input, int offset, int length, byte[] output, int outputOffset)
    {
        return spi.engineDoFinal(input, offset, length, output, outputOffset);
    }

    // Wrapping and AAD have no CipherSpi method the engine can override (their translated defaults are refused by
    // the oracle-gated emit): the engine's SPI implements them directly, and another SPI throws as CipherSpi's
    // defaults do.
    static byte[] wrap(CipherSpi spi, Key key)
    {
        return engine(spi).wrapKey(key);
    }

    static Key unwrap(CipherSpi spi, byte[] wrappedKey, string algorithm, int type)
    {
        return engine(spi).unwrapKey(wrappedKey, algorithm, type);
    }

    static void updateAAD(CipherSpi spi, byte[] src, int offset, int len)
    {
        engine(spi).updateAad(src, offset, len);
    }

    private static auto engine(CipherSpi spi)
    {
        import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
        import flint.javax.crypto.internal.ciphers : EngineCipherSpi;

        auto engine = cast(EngineCipherSpi) spi;
        if (engine is null)
        {
            enum message = "The underlying Cipher implementation does not support this method";
            throw new UnsupportedOperationException(message);
        }
        return engine;
    }
}

version (unittest) private byte[] unhex(string text) pure
{
    auto bytes = new byte[text.length / 2];
    foreach (index, ref value; bytes)
    {
        int digit(char ch) pure
        {
            return ch <= '9' ? ch - '0' : ch - 'a' + 10;
        }

        value = cast(byte)(digit(text[2 * index]) << 4 | digit(text[2 * index + 1]));
    }
    return bytes;
}

version (unittest) private string hex(scope const(byte)[] bytes) pure
{
    enum digits = "0123456789abcdef";
    string text;
    foreach (value; bytes)
        text ~= [digits[(value >> 4) & 15], digits[value & 15]];
    return text;
}

@("Cipher: NIST SP 800-38A AES-CBC and the GCM specification's test cases")
unittest
{
    import flint.javax.crypto.spec.gcmparameterspec : GCMParameterSpec;
    import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;
    import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

    version (FlintNativeOpenssl)
    {
        auto key = new SecretKeySpec(unhex("2b7e151628aed2a6abf7158809cf4f3c"), "AES");
        auto iv = new IvParameterSpec(unhex("000102030405060708090a0b0c0d0e0f"));
        auto cbc = Cipher.getInstance("AES/CBC/NoPadding");
        assert(cbc.getProvider().getName() == "SunJCE" && cbc.getBlockSize() == 16);
        cbc.init(Cipher.ENCRYPT_MODE, key, iv);
        assert(hex(cbc.doFinal(unhex("6bc1bee22e409f96e93d7e117393172a"))) == "7649abac8119b246cee98e9b12e9197d");
        // doFinal restarts with the same key and IV.
        assert(hex(cbc.doFinal(unhex("6bc1bee22e409f96e93d7e117393172a"))) == "7649abac8119b246cee98e9b12e9197d");
        assert(hex(cbc.getIV()) == "000102030405060708090a0b0c0d0e0f");

        auto zero = new SecretKeySpec(new byte[16], "AES");
        auto gcm = Cipher.getInstance("AES/GCM/NoPadding");
        gcm.init(Cipher.ENCRYPT_MODE, zero, new GCMParameterSpec(128, new byte[12]));
        assert(hex(gcm.doFinal(new byte[16])) == "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf");
        assert(collectMessage(() { gcm.update(new byte[1]); }) == "Cannot reuse iv for GCM encryption");
        gcm.init(Cipher.DECRYPT_MODE, zero, new GCMParameterSpec(128, new byte[12]));
        assert(gcm.update(unhex("0388dace60b6a392f328c2b971b2fe78")).length == 0);
        assert(gcm.doFinal(unhex("ab6e47d42cec13bdf53a67b21257bddf")) == new byte[16]);
        assert(collectMessage(() {
                gcm.doFinal(unhex("0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bdd0"));
            }) == "Tag mismatch");
    }
}

@("Cipher: round trips for padded AES, ChaCha20-Poly1305 and RSA-OAEP")
unittest
{
    import flint.java.security.keypairgenerator : KeyPairGenerator;
    import flint.javax.crypto.keygenerator : KeyGenerator;
    import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;

    version (FlintNativeOpenssl)
    {
        auto message = cast(byte[]) "attack at dawn, bring snacks".dup;
        auto aes = KeyGenerator.getInstance("AES").generateKey();
        foreach (transformation; [
            "AES", "AES/ECB/PKCS5Padding", "AES/CBC/PKCS5Padding", "AES/CTR/NoPadding",
            "AES/CFB8/NoPadding", "AES/OFB/NoPadding"
        ])
        {
            auto encrypt = Cipher.getInstance(transformation);
            encrypt.init(Cipher.ENCRYPT_MODE, aes);
            auto first = encrypt.update(message[0 .. 5]);
            auto ciphertext = first ~ encrypt.doFinal(message[5 .. $]);
            auto decrypt = Cipher.getInstance(transformation);
            if (encrypt.getIV() is null)
                decrypt.init(Cipher.DECRYPT_MODE, aes);
            else
                decrypt.init(Cipher.DECRYPT_MODE, aes, new IvParameterSpec(encrypt.getIV()));
            assert(decrypt.doFinal(ciphertext) == message, transformation);
        }
        auto chacha = KeyGenerator.getInstance("ChaCha20").generateKey();
        auto seal = Cipher.getInstance("ChaCha20-Poly1305");
        seal.init(Cipher.ENCRYPT_MODE, chacha);
        seal.updateAAD(cast(byte[]) "header".dup);
        auto sealed = seal.doFinal(message);
        assert(sealed.length == message.length + 16);
        auto open = Cipher.getInstance("ChaCha20-Poly1305");
        open.init(Cipher.DECRYPT_MODE, chacha, new IvParameterSpec(seal.getIV()));
        open.updateAAD(cast(byte[]) "header".dup);
        assert(open.doFinal(sealed) == message);

        auto rsaGenerator = KeyPairGenerator.getInstance("RSA");
        rsaGenerator.initialize(1024);
        auto pair = rsaGenerator.generateKeyPair();
        foreach (transformation; [
            "RSA/ECB/PKCS1Padding", "RSA/ECB/OAEPWithSHA-256AndMGF1Padding", "RSA"
        ])
        {
            auto encrypt = Cipher.getInstance(transformation);
            encrypt.init(Cipher.ENCRYPT_MODE, pair.getPublic());
            auto ciphertext = encrypt.doFinal(message);
            assert(ciphertext.length == 128);
            auto decrypt = Cipher.getInstance(transformation);
            decrypt.init(Cipher.DECRYPT_MODE, pair.getPrivate());
            assert(decrypt.doFinal(ciphertext) == message, transformation);
        }
    }
}

@("Cipher: RSA-OAEP with an explicit label (PSource.PSpecified)")
unittest
{
    import flint.java.security.keypairgenerator : KeyPairGenerator;
    import flint.java.security.spec.mgf1parameterspec : MGF1ParameterSpec;
    import flint.javax.crypto.badpaddingexception : BadPaddingException;
    import flint.javax.crypto.spec.oaepparameterspec : OAEPParameterSpec;
    import flint.javax.crypto.spec.psourcepspecified : PSourcePSpecified;
    import std.exception : collectException;

    version (FlintNativeOpenssl)
    {
        auto generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(1024);
        auto pair = generator.generateKeyPair();
        auto spec = new OAEPParameterSpec("SHA-256", "MGF1", new MGF1ParameterSpec("SHA-256"),
                new PSourcePSpecified(cast(byte[]) "label".dup));
        auto encrypt = Cipher.getInstance("RSA/ECB/OAEPPadding");
        encrypt.init(Cipher.ENCRYPT_MODE, pair.getPublic(), spec);
        auto ciphertext = encrypt.doFinal(cast(byte[]) "secret".dup);
        auto decrypt = Cipher.getInstance("RSA/ECB/OAEPPadding");
        decrypt.init(Cipher.DECRYPT_MODE, pair.getPrivate(), spec);
        assert(decrypt.doFinal(ciphertext) == cast(byte[]) "secret".dup);
        auto other = new OAEPParameterSpec("SHA-256", "MGF1", new MGF1ParameterSpec("SHA-256"),
                new PSourcePSpecified(cast(byte[]) "other".dup));
        decrypt.init(Cipher.DECRYPT_MODE, pair.getPrivate(), other);
        assert(collectException!BadPaddingException(decrypt.doFinal(ciphertext)) !is null);
    }
}

@("Cipher: Java's transformation and state messages")
unittest
{
    import flint.java.security.nosuchproviderexception : NoSuchProviderException;
    import std.exception : collectException;

    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("")).msg == "Null or empty transformation");
    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("AES/CBC"))
            .msg == "Invalid transformation format:AES/CBC");
    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("/CBC/NoPadding"))
            .msg == "Invalid transformation: algorithm not specified-/CBC/NoPadding");
    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("AES/ /NoPadding"))
            .msg == "Invalid transformation: missing mode and/or padding-AES/ /NoPadding");
    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("DES/CBC/NoPadding"))
            .msg == "Cannot find any provider supporting DES/CBC/NoPadding");
    assert(collectException!NoSuchAlgorithmException(Cipher.getInstance("AES/XTS/NoPadding"))
            .msg == "Cannot find any provider supporting AES/XTS/NoPadding");
    assert(collectException!NoSuchPaddingException(Cipher.getInstance("AES/CBC/ISO10126Padding",
            "SunJCE")).msg == "Padding not supported: ISO10126Padding");
    assert(collectException!NoSuchProviderException(Cipher.getInstance("AES", "BC")).msg == "No such provider: BC");
    assert(collectException!IllegalArgumentException(Cipher.getInstance("AES", "")).msg == "Missing provider");
    version (FlintNativeOpenssl)
    {
        auto cipher = Cipher.getInstance("aes/cbc/pkcs5padding");
        assert(cipher.getAlgorithm() == "aes/cbc/pkcs5padding");
        assert(collectException!IllegalStateException(cipher.update(new byte[1])).msg == "Cipher not initialized");
        assert(collectException!InvalidParameterException(cipher.init(7, null)).msg == "Invalid operation mode");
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
