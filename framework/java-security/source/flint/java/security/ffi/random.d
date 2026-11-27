// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module flint.java.security.ffi.random;

@safe:
nothrow @nogc:

package(flint.java.security) enum RandomStatus : int
{
    ok,
    argument,
    unavailable,
    memory,
    provider,
}

private struct RandomHandle;

extern (C) private
{
    int flint_java_random_open(RandomHandle** random) @system;
    void flint_java_random_close(RandomHandle* random) @system;
    int flint_java_random_next_bytes(RandomHandle* random, byte* output, size_t length) @system;
    int flint_java_random_supplement(RandomHandle* random, const(byte)* input, size_t length) @system;
    int flint_java_random_generate_seed(byte* output, size_t length) @system;
}

package(flint.java.security) struct NativeRandom
{
    private RandomHandle* handle;

    @disable this(this);

    ~this()
    {
        close();
    }

    // SAFETY: The call writes to the live handle field synchronously. An initialized owner keeps its handle.
    @trusted RandomStatus initialize()
    {
        if (handle !is null)
            return RandomStatus.argument;
        version (FlintNativeOpenssl)
            return cast(RandomStatus) flint_java_random_open(&handle);
        else
            return RandomStatus.unavailable;
    }

    // SAFETY: This noncopyable owner consumes its handle exactly once, then leaves a null handle.
    @trusted void close()
    {
        version (FlintNativeOpenssl)
            flint_java_random_close(handle);
        handle = null;
    }

    // SAFETY: The shim accepts a null or owned handle and writes only within the provided slice without retaining it.
    @trusted RandomStatus nextBytes(scope byte[] output)
    {
        version (FlintNativeOpenssl)
            return cast(RandomStatus) flint_java_random_next_bytes(handle, output.ptr, output.length);
        else
            return RandomStatus.unavailable;
    }

    // SAFETY: A call owns its provider context and writes only within the borrowed slice before returning.
    @trusted static RandomStatus generateSeed(scope byte[] output)
    {
        if (output.length == 0)
            return RandomStatus.ok;
        version (FlintNativeOpenssl)
            return cast(RandomStatus) flint_java_random_generate_seed(output.ptr, output.length);
        else
            return RandomStatus.unavailable;
    }

    // SAFETY: The shim reads the full slice synchronously under the provider's lock and never retains the pointer.
    @trusted RandomStatus supplement(scope const(byte)[] input)
    {
        version (FlintNativeOpenssl)
            return cast(RandomStatus) flint_java_random_supplement(handle, input.ptr, input.length);
        else
            return RandomStatus.unavailable;
    }
}
