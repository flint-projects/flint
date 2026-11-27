// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module secure_random_algorithm_test;

import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.securerandom : SecureRandom;

@safe:

@("SecureRandom folds only the ASCII letters in built-in names and keeps rejection text")
unittest
{
    foreach (size_t value; 0 .. 256)
    {
        char[4] raw = ['D', 'R', 'B', cast(char) value];
        const name = raw[].idup;
        version (FlintNativeOpenssl)
            const accepted = value == 'G' || value == 'g';
        else
            const accepted = false;
        try
        {
            auto random = SecureRandom.getInstance(name);
            assert(accepted && random.getAlgorithm() == name);
        }
        catch (NoSuchAlgorithmException failure)
        {
            assert(!accepted && failure.getMessage() == name ~ " SecureRandom not available");
        }
    }
}
