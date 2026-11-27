// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module secure_random_contract_test;

import flint.java.security.securerandom : SecureRandom;

@safe:

version (FlintNativeOpenssl)
{
    @("SecureRandom returns the requested seed length across provider chunks")
    unittest
    {
        foreach (algorithm; ["DRBG", "NativePRNG"])
        {
            auto random = SecureRandom.getInstance(algorithm);
            foreach (length; [0, 7, 127, 128, 129, 259, 1025, 5001])
            {
                assert(random.generateSeed(length).length == length);
                assert(SecureRandom.getSeed(length).length == length);
            }
            foreach (length; [int.min, -3])
            {
                assertNegativeSeedRejected(() { random.generateSeed(length); });
                assertNegativeSeedRejected(() { SecureRandom.getSeed(length); });
            }
        }
    }

    private void assertNegativeSeedRejected(scope void delegate() @safe operation)
    {
        import flint.java.lang : IllegalArgumentException;

        try
        {
            operation();
            assert(0, "negative seed length accepted");
        }
        catch (IllegalArgumentException failure)
        {
            assert(failure.getMessage() == "numBytes cannot be negative");
        }
    }

    @("Concurrent callers can seed and generate from one SecureRandom")
    @system unittest
    {
        import core.atomic : atomicLoad, atomicOp, atomicStore;
        import core.thread : Thread;

        foreach (algorithm; ["DRBG", "NativePRNG"])
        {
            auto random = SecureRandom.getInstance(algorithm);
            scope (exit)
                destroy(random);

            shared uint ready;
            shared bool start;
            Thread[4] threads;
            size_t started;
            size_t joined;
            scope (exit)
            {
                atomicStore(start, true);
                foreach (thread; threads[joined .. started])
                    thread.join(false);
            }

            foreach (index, ref thread; threads)
            {
                const worker = index;
                thread = new Thread({
                    atomicOp!"+="(ready, 1u);
                    while (!atomicLoad(start))
                        Thread.yield();

                    byte[40] storage;
                    const outputLength = 33 + worker;
                    foreach (call; 1 .. 48)
                    {
                        storage[0] = 0x4b;
                        storage[outputLength + 1] = 0x29;
                        random.setSeed(cast(long) worker * 47 + call);
                        random.nextBytes(storage[1 .. outputLength + 1]);
                        assert(storage[0] == 0x4b && storage[outputLength + 1] == 0x29);
                        assert(random.generateSeed(cast(int)(131 + worker)).length == 131 + worker);
                    }
                }).start();
                ++started;
            }
            while (atomicLoad(ready) != threads.length)
                Thread.yield();
            atomicStore(start, true);
            while (joined < started)
                threads[joined++].join();
        }
    }
}
