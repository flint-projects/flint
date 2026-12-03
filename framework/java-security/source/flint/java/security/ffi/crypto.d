// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The JCA engine's calls into native/ffi/flint_java_security_{mac,cipher,pkey}.c: HMAC, PBKDF2, symmetric ciphers
/// and asymmetric keys over the pinned OpenSSL. Each owner struct is noncopyable and frees its handle once; no call
/// retains a D buffer. flint:java-security and flint:java-crypto use it; applications never import ffi modules.
module flint.java.security.ffi.crypto;

@safe:
nothrow @nogc:

/// flint_java_crypto_status.
enum CryptoStatus : int
{
    ok,
    argument,
    unavailable,
    memory,
    provider,
    shortOutput,
    invalidKey,
    badTag,
    badPadding,
    mismatch,
    encoding,
}

/// flint_java_pkey_type.
enum PkeyType : int
{
    other,
    rsa,
    rsaPss,
    ec,
    ed25519,
    ed448,
    x25519,
    x448,
}

/// flint_java_rsa_padding.
enum RsaPadding : int
{
    standard,
    pkcs1,
    pss,
    none,
    oaep,
}

private struct MacHandle;
private struct CipherHandle;
private struct PkeyHandle;
private struct SignHandle;

extern (C) private
{
    int flint_java_mac_open(const(char)*, size_t, MacHandle**, size_t*) @system;
    int flint_java_mac_init(MacHandle*, const(ubyte)*, size_t) @system;
    int flint_java_mac_update(MacHandle*, const(ubyte)*, size_t) @system;
    int flint_java_mac_finish(MacHandle*, ubyte*, size_t) @system;
    int flint_java_mac_reset(MacHandle*) @system;
    int flint_java_mac_copy(const(MacHandle)*, MacHandle**) @system;
    void flint_java_mac_close(MacHandle*) @system;
    int flint_java_pbkdf2(const(char)*, size_t, const(ubyte)*, size_t, const(ubyte)*, size_t,
            ulong, ubyte*, size_t) @system;
    int flint_java_cipher_open(CipherHandle**) @system;
    int flint_java_cipher_start(CipherHandle*, const(char)*, size_t, int, const(ubyte)*, size_t,
            const(ubyte)*, size_t, int) @system;
    int flint_java_cipher_aad(CipherHandle*, const(ubyte)*, size_t) @system;
    int flint_java_cipher_update(CipherHandle*, const(ubyte)*, size_t, ubyte*, size_t, size_t*) @system;
    int flint_java_cipher_finish(CipherHandle*, ubyte*, size_t, size_t*) @system;
    int flint_java_cipher_get_tag(CipherHandle*, ubyte*, size_t) @system;
    int flint_java_cipher_set_tag(CipherHandle*, const(ubyte)*, size_t) @system;
    void flint_java_cipher_close(CipherHandle*) @system;
    int flint_java_pkey_generate(const(char)*, size_t, uint, const(char)*, size_t, PkeyHandle**) @system;
    int flint_java_pkey_from_public(const(ubyte)*, size_t, PkeyHandle**) @system;
    int flint_java_pkey_from_private(const(ubyte)*, size_t, PkeyHandle**) @system;
    int flint_java_pkey_public_der(const(PkeyHandle)*, ubyte*, size_t, size_t*) @system;
    int flint_java_pkey_private_der(const(PkeyHandle)*, ubyte*, size_t, size_t*) @system;
    int flint_java_pkey_type(const(PkeyHandle)*) @system;
    int flint_java_pkey_bn_param(const(PkeyHandle)*, const(char)*, size_t, ubyte*, size_t, size_t*) @system;
    int flint_java_pkey_bits(const(PkeyHandle)*) @system;
    void flint_java_pkey_free(PkeyHandle*) @system;
    int flint_java_sign_open(const(PkeyHandle)*, int, const(char)*, size_t, int, int,
            const(char)*, size_t, int, SignHandle**) @system;
    int flint_java_sign_update(SignHandle*, const(ubyte)*, size_t) @system;
    int flint_java_sign_size(const(SignHandle)*, size_t*) @system;
    int flint_java_sign_finish(SignHandle*, ubyte*, size_t, size_t*) @system;
    int flint_java_verify_finish(SignHandle*, const(ubyte)*, size_t) @system;
    void flint_java_sign_close(SignHandle*) @system;
    int flint_java_pkey_derive(const(PkeyHandle)*, const(PkeyHandle)*, ubyte*, size_t, size_t*) @system;
    int flint_java_rsa_crypt(const(PkeyHandle)*, int, int, const(char)*, size_t, const(char)*,
            size_t, const(ubyte)*, size_t, const(ubyte)*, size_t, ubyte*, size_t, size_t*) @system;
    int flint_java_rsa_size(const(PkeyHandle)*, size_t*) @system;
}

version (FlintNativeOpenssl)
    private enum linked = true;
else
    private enum linked = false;

/// HMAC over an OpenSSL digest.
struct NativeMac
{
nothrow @nogc:
    private MacHandle* handle;
    private size_t length;

    @disable this(this);

    ~this()
    {
        close();
    }

    /// The MAC length in bytes, after `open`.
    size_t macLength() const
    {
        return length;
    }

    // SAFETY: The shim writes the two live out-fields synchronously and copies the name. Only an empty owner opens.
    @trusted CryptoStatus open(scope const(char)[] digest)
    {
        if (handle !is null)
            return CryptoStatus.argument;
        static if (linked)
            return cast(CryptoStatus) flint_java_mac_open(digest.ptr, digest.length, &handle, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim copies the key into OpenSSL within its slice length and keeps no pointer to it.
    @trusted CryptoStatus initialize(scope const(ubyte)[] key)
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_mac_init(handle, key.ptr, key.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim reads the input within its slice length synchronously and never retains it.
    @trusted CryptoStatus update(scope const(ubyte)[] input)
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_mac_update(handle, input.ptr, input.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim checks the capacity before writing the MAC and never retains the output slice.
    @trusted CryptoStatus finish(scope ubyte[] output)
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_mac_finish(handle, output.ptr, output.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: Only the owner passes its live handle; the shim accepts an unkeyed one.
    @trusted CryptoStatus reset()
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument : cast(CryptoStatus) flint_java_mac_reset(handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The copy is an independent OpenSSL context; only an empty target owner receives it.
    @trusted CryptoStatus copyTo(ref NativeMac target) const
    {
        if (handle is null || target.handle !is null)
            return CryptoStatus.argument;
        static if (linked)
        {
            const status = cast(CryptoStatus) flint_java_mac_copy(handle, &target.handle);
            if (status == CryptoStatus.ok)
                target.length = length;
            return status;
        }
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The handle belongs to this noncopyable owner and is freed once; close leaves it null.
    @trusted void close()
    {
        static if (linked)
            flint_java_mac_close(handle);
        handle = null;
        length = 0;
    }
}

// SAFETY: The shim reads every input within its slice length, writes exactly output.length bytes, and retains
// nothing.
@trusted CryptoStatus pbkdf2(scope const(char)[] digest, scope const(ubyte)[] password,
        scope const(ubyte)[] salt, ulong iterations, scope ubyte[] output)
{
    static if (linked)
        return cast(CryptoStatus) flint_java_pbkdf2(digest.ptr, digest.length, password.ptr,
                password.length, salt.ptr, salt.length, iterations, output.ptr, output.length);
    else
        return CryptoStatus.unavailable;
}

/// A symmetric cipher context.
struct NativeCipher
{
nothrow @nogc:
    private CipherHandle* handle;

    @disable this(this);

    ~this()
    {
        close();
    }

    // SAFETY: The shim writes the live handle field synchronously; only an empty owner opens.
    @trusted private CryptoStatus open()
    {
        static if (linked)
            return handle !is null ? CryptoStatus.ok : cast(CryptoStatus) flint_java_cipher_open(&handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim copies the name, key and IV within their slice lengths into OpenSSL and keeps no pointer.
    @trusted CryptoStatus start(scope const(char)[] name, bool encrypt, scope const(ubyte)[] key,
            scope const(ubyte)[] iv, bool padding)
    {
        const opened = open();
        if (opened != CryptoStatus.ok)
            return opened;
        static if (linked)
            return cast(CryptoStatus) flint_java_cipher_start(handle, name.ptr, name.length,
                    encrypt, key.ptr, key.length, iv.ptr, iv.length, padding);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim reads the AAD within its slice length synchronously.
    @trusted CryptoStatus aad(scope const(ubyte)[] data)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_cipher_aad(handle, data.ptr, data.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim checks the output capacity (input + block) before writing, and retains neither slice.
    @trusted CryptoStatus update(scope const(ubyte)[] input, scope ubyte[] output, out size_t written)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider : cast(CryptoStatus) flint_java_cipher_update(handle,
                    input.ptr, input.length, output.ptr, output.length, &written);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim stages the final block and copies it only within the output's capacity.
    @trusted CryptoStatus finish(scope ubyte[] output, out size_t written)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_cipher_finish(handle, output.ptr, output.length, &written);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim writes exactly tag.length (at most 16) bytes.
    @trusted CryptoStatus getTag(scope ubyte[] tag)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_cipher_get_tag(handle, tag.ptr, tag.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim copies the tag within its slice length into the OpenSSL context.
    @trusted CryptoStatus setTag(scope const(ubyte)[] tag)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_cipher_set_tag(handle, tag.ptr, tag.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The handle belongs to this noncopyable owner and is freed once.
    @trusted void close()
    {
        static if (linked)
            flint_java_cipher_close(handle);
        handle = null;
    }
}

/// An OpenSSL asymmetric key (EVP_PKEY), owned for the duration of one operation.
struct NativeKey
{
nothrow @nogc:
    private PkeyHandle* handle;

    @disable this(this);

    ~this()
    {
        close();
    }

    /// Whether this owner holds a key.
    bool loaded() const
    {
        return handle !is null;
    }

    // SAFETY: The shim copies the type and group names and writes the live handle synchronously; only an empty owner
    // generates.
    @trusted CryptoStatus generate(scope const(char)[] type, uint bits, scope const(char)[] group)
    {
        if (handle !is null)
            return CryptoStatus.argument;
        static if (linked)
            return cast(CryptoStatus) flint_java_pkey_generate(type.ptr, type.length, bits,
                    group.ptr, group.length, &handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim decodes the DER within its slice length and keeps no pointer to it.
    @trusted CryptoStatus fromPublic(scope const(ubyte)[] der)
    {
        if (handle !is null)
            return CryptoStatus.argument;
        static if (linked)
            return cast(CryptoStatus) flint_java_pkey_from_public(der.ptr, der.length, &handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: As fromPublic, for a PKCS#8 PrivateKeyInfo.
    @trusted CryptoStatus fromPrivate(scope const(ubyte)[] der)
    {
        if (handle !is null)
            return CryptoStatus.argument;
        static if (linked)
            return cast(CryptoStatus) flint_java_pkey_from_private(der.ptr, der.length, &handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: A null output only reports the length; otherwise the shim checks the capacity before copying.
    @trusted CryptoStatus publicDer(scope ubyte[] output, out size_t length) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_pkey_public_der(handle, output.ptr, output.length, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: As publicDer, for the PKCS#8 encoding.
    @trusted CryptoStatus privateDer(scope ubyte[] output, out size_t length) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_pkey_private_der(handle, output.ptr, output.length, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: A null output only reports the length; otherwise the shim checks the capacity before writing the
    // big-endian bytes, copies the name, and retains nothing.
    @trusted CryptoStatus bnParam(scope const(char)[] name, scope ubyte[] output, out size_t length) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument : cast(CryptoStatus) flint_java_pkey_bn_param(handle,
                    name.ptr, name.length, output.ptr, output.length, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim only reads the live key's type and size.
    @trusted PkeyType type() const
    {
        static if (linked)
            return cast(PkeyType) flint_java_pkey_type(handle);
        else
            return PkeyType.other;
    }

    // SAFETY: The shim only reads the live key's bit size; a null handle reports 0.
    @trusted int bits() const
    {
        static if (linked)
            return flint_java_pkey_bits(handle);
        else
            return 0;
    }

    // SAFETY: The handle belongs to this noncopyable owner and is freed once (signature contexts hold their own
    // reference).
    @trusted void close()
    {
        static if (linked)
            flint_java_pkey_free(handle);
        handle = null;
    }

    // SAFETY: Both keys stay alive for the synchronous call; the shim checks the output capacity.
    @trusted CryptoStatus derive(ref const NativeKey peer, scope ubyte[] output, out size_t length) const
    {
        static if (linked)
            return handle is null || peer.handle is null ? CryptoStatus.argument
                : cast(CryptoStatus) flint_java_pkey_derive(handle, peer.handle, output.ptr, output.length, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim reads the names, label and input within their lengths and writes at most output.length.
    @trusted CryptoStatus rsaCrypt(bool encrypt, RsaPadding padding, scope const(char)[] oaepDigest,
            scope const(char)[] mgf1, scope const(ubyte)[] label, scope const(ubyte)[] input,
            scope ubyte[] output, out size_t written) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument : cast(CryptoStatus) flint_java_rsa_crypt(handle,
                    encrypt, padding, oaepDigest.ptr, oaepDigest.length, mgf1.ptr, mgf1.length,
                    label.ptr, label.length, input.ptr, input.length, output.ptr, output.length, &written);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim only reads the live key's size.
    @trusted CryptoStatus rsaSize(out size_t length) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.argument : cast(CryptoStatus) flint_java_rsa_size(handle, &length);
        else
            return CryptoStatus.unavailable;
    }
}

/// A signing or verifying context. It holds its own reference to the key.
struct NativeSign
{
nothrow @nogc:
    private SignHandle* handle;

    @disable this(this);

    ~this()
    {
        close();
    }

    /// Whether this owner holds a context.
    bool started() const
    {
        return handle !is null;
    }

    // SAFETY: The shim copies the names, takes its own key reference and writes the live handle synchronously.
    @trusted CryptoStatus open(ref const NativeKey key, bool verify, scope const(char)[] digest,
            RsaPadding padding, int saltLength, scope const(char)[] mgf1, bool p1363)
    {
        close();
        static if (linked)
            return key.handle is null ? CryptoStatus.argument : cast(CryptoStatus) flint_java_sign_open(key.handle,
                    verify, digest.ptr, digest.length, padding, saltLength, mgf1.ptr, mgf1.length, p1363, &handle);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim digests or copies the input within its slice length and never retains the slice.
    @trusted CryptoStatus update(scope const(ubyte)[] input)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_sign_update(handle, input.ptr, input.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim only reads the context's signature bound.
    @trusted CryptoStatus maxLength(out size_t length) const
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider : cast(CryptoStatus) flint_java_sign_size(handle, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim stages the signature and copies it only within the output's capacity.
    @trusted CryptoStatus sign(scope ubyte[] output, out size_t length)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_sign_finish(handle, output.ptr, output.length, &length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The shim reads the signature within its slice length synchronously.
    @trusted CryptoStatus verify(scope const(ubyte)[] signature)
    {
        static if (linked)
            return handle is null ? CryptoStatus.provider
                : cast(CryptoStatus) flint_java_verify_finish(handle, signature.ptr, signature.length);
        else
            return CryptoStatus.unavailable;
    }

    // SAFETY: The handle belongs to this noncopyable owner and is freed once, releasing its key reference.
    @trusted void close()
    {
        static if (linked)
            flint_java_sign_close(handle);
        handle = null;
    }
}
