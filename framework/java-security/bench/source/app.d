// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module app;

import core.stdc.stdio : fwrite, stdout;
import flint.java.security.messagedigest : MessageDigest;
import flint.java.security.securerandom : SecureRandom;

int main(string[] arguments)
{
    const input = arguments.length > 1 ? arguments[1] : "abc";
    const digest = MessageDigest.getInstance("MD5").digest(cast(const(byte)[]) input);
    if (fwrite(digest.ptr, 1, digest.length, stdout) != digest.length)
        return 1;

    auto random = SecureRandom.getInstance("DRBG");
    scope (exit)
        destroy(random);

    const seed = random.generateSeed(16);
    random.setSeed(seed);
    byte[16] output;
    random.nextBytes(output[]);
    return fwrite(output.ptr, 1, output.length, stdout) == output.length ? 0 : 1;
}
