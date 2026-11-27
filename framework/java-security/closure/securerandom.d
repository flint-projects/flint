// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module securerandom_probe;

import core.stdc.stdio : fwrite, stdout;
import flint.java.security.securerandom : SecureRandom;

int main()
{
    auto random = SecureRandom.getInstance("DRBG");
    scope (exit)
        destroy(random);

    const seed = random.generateSeed(16);
    random.setSeed(seed);

    byte[16] output;
    random.nextBytes(output[]);
    return fwrite(output.ptr, 1, output.length, stdout) == output.length ? 0 : 1;
}
