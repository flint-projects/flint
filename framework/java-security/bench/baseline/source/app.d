// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module app;

import core.stdc.stdio : fwrite, stdout;

pragma(mangle, "EVP_Q_digest") extern (C) private int digestOnce(void* context, const(char)* name,
        const(char)* properties, const(void)* input, size_t length, ubyte* output, size_t* outputLength);

private struct RandomHandle;
extern (C) private
{
    int flint_java_random_open(RandomHandle** random);
    void flint_java_random_close(RandomHandle* random);
    int flint_java_random_next_bytes(RandomHandle* random, byte* output, size_t length);
    int flint_java_random_supplement(RandomHandle* random, const(byte)* input, size_t length);
    int flint_java_random_generate_seed(byte* output, size_t length);
}

int main(string[] arguments)
{
    const input = arguments.length > 1 ? arguments[1] : "abc";
    ubyte[16] digest;
    size_t length;
    if (digestOnce(null, "MD5", null, input.ptr, input.length, digest.ptr, &length) != 1 || length != digest.length)
        return 1;
    if (fwrite(digest.ptr, 1, digest.length, stdout) != digest.length)
        return 1;

    RandomHandle* random;
    if (flint_java_random_open(&random) != 0)
        return 1;
    scope (exit)
        flint_java_random_close(random);

    auto seed = new byte[16];
    if (flint_java_random_generate_seed(seed.ptr, seed.length) != 0
            || flint_java_random_supplement(random, seed.ptr, seed.length) != 0)
        return 1;

    byte[16] output;
    if (flint_java_random_next_bytes(random, output.ptr, output.length) != 0)
        return 1;
    return fwrite(output.ptr, 1, output.length, stdout) == output.length ? 0 : 1;
}
