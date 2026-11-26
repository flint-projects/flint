// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module flint.java.security.ffi.digest;

@safe:
nothrow @nogc:

package(flint.java.security) enum DigestAlgorithm : int
{
    md5,
    sha1,
    sha224,
    sha256,
    sha384,
    sha512,
    sha512_224,
    sha512_256,
    sha3_224,
    sha3_256,
    sha3_384,
    sha3_512,
}

package(flint.java.security) enum DigestStatus : int
{
    ok,
    argument,
    unavailable,
    memory,
    provider,
    shortOutput,
}

private struct DigestHandle;

extern (C) private
{
    int flint_java_digest_open(int algorithm, DigestHandle** digest, size_t* length) @system;
    void flint_java_digest_close(DigestHandle* digest) @system;
    int flint_java_digest_update(DigestHandle* digest, const(byte)* input, size_t length) @system;
    int flint_java_digest_reset(DigestHandle* digest) @system;
    int flint_java_digest_finish(DigestHandle* digest, byte* output, size_t capacity) @system;
}

package(flint.java.security) struct NativeDigest
{
    private DigestHandle* handle;
    private size_t digestLength;

    @disable this(this);

    ~this()
    {
        close();
    }

    size_t getDigestLength() const
    {
        return digestLength;
    }

    // SAFETY: The shim writes these two live fields synchronously. Only an empty owner acquires a handle.
    @trusted DigestStatus initialize(DigestAlgorithm algorithm)
    {
        if (handle !is null)
            return DigestStatus.argument;
        version (FlintNativeOpenssl)
            return cast(DigestStatus) flint_java_digest_open(algorithm, &handle, &digestLength);
        else
            return DigestStatus.unavailable;
    }

    // SAFETY: The handle belongs to this noncopyable owner. Clear consumes it and leaves a null handle.
    @trusted void close()
    {
        version (FlintNativeOpenssl)
            flint_java_digest_close(handle);
        handle = null;
        digestLength = 0;
    }

    // SAFETY: Only the owner can pass its handle. The shim consumes the input within its slice length and never retains it.
    @trusted DigestStatus update(scope const(byte)[] input)
    {
        version (FlintNativeOpenssl)
            return cast(DigestStatus) flint_java_digest_update(handle, input.ptr, input.length);
        else
            return DigestStatus.unavailable;
    }

    // SAFETY: The shim accepts a null or live handle from the owner and obtains no D buffer.
    @trusted DigestStatus reset()
    {
        version (FlintNativeOpenssl)
            return cast(DigestStatus) flint_java_digest_reset(handle);
        else
            return DigestStatus.unavailable;
    }

    // SAFETY: The shim checks capacity before writing, never retains the slice, and accepts a null handle.
    @trusted DigestStatus finish(scope byte[] output)
    {
        version (FlintNativeOpenssl)
            return cast(DigestStatus) flint_java_digest_finish(handle, output.ptr, output.length);
        else
            return DigestStatus.unavailable;
    }
}
