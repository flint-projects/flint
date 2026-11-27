// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module securerandom_control;

import core.stdc.stdio : fwrite, stdout;

private struct RandomHandle;
extern (C) private
{
    int flint_java_random_open(RandomHandle** random);
    void flint_java_random_close(RandomHandle* random);
    int flint_java_random_next_bytes(RandomHandle* random, byte* output, size_t length);
    int flint_java_random_supplement(RandomHandle* random, const(byte)* input, size_t length);
    int flint_java_random_generate_seed(byte* output, size_t length);
}

int main()
{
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
