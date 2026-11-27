// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module secure_random_dispatch_test;

import flint.java.security.securerandom : SecureRandom;
import flint.java.util.random.random : Random;

@safe:

private final class Probe : SecureRandom
{
    int longSeedCalls;
    long lastLongSeed;
    int arraySeedCalls;
    byte[] lastArraySeed;
    int lastOutputLength = -1;

    this()
    {
        super();
    }

    this(scope const(byte)[] seed)
    {
        super(seed);
    }

    override void setSeed(long seed)
    {
        ++longSeedCalls;
        lastLongSeed = seed;
        super.setSeed(seed);
    }

    override void setSeed(scope const(byte)[] seed)
    {
        ++arraySeedCalls;
        lastArraySeed = seed.dup;
    }

    override void nextBytes(scope byte[] output)
    {
        lastOutputLength = cast(int) output.length;
        const byte[4] fixture = [cast(byte) 0x81, 0x23, 0x45, 0x67];
        output[] = fixture[0 .. output.length];
    }

    int bitResult(int width)
    {
        return next(width);
    }
}

@("SecureRandom uses the Random constructor's virtual zero seed without reseeding")
unittest
{
    auto defaults = new Probe;
    assert(defaults.longSeedCalls == 1 && defaults.lastLongSeed == 0);
    assert(defaults.arraySeedCalls == 0);

    auto seeded = new Probe([cast(byte) 7, 3]);
    assert(seeded.longSeedCalls == 1 && seeded.lastLongSeed == 0);
    assert(seeded.arraySeedCalls == 0);
}

@("SecureRandom dispatches nonzero long seeds as little-endian bytes")
unittest
{
    auto probe = new Probe;
    Random throughBase = probe;
    throughBase.setSeed(0L);
    assert(probe.longSeedCalls == 2 && probe.arraySeedCalls == 0);

    throughBase.setSeed(0x0102030405060708L);
    assert(probe.arraySeedCalls == 1);
    assert(probe.lastArraySeed == [8, 7, 6, 5, 4, 3, 2, 1]);

    throughBase.setSeed(-2L);
    assert(probe.arraySeedCalls == 2);
    assert(probe.lastArraySeed == [-2, -1, -1, -1, -1, -1, -1, -1]);
}

@("SecureRandom requests the exact byte count and extracts the high-order bits")
unittest
{
    auto probe = new Probe;
    immutable int[] widths = [0, 1, 7, 8, 9, 15, 16, 24, 31, 32];
    immutable uint[] bits = [
        0u, 1, 0x40, 0x81, 0x102, 0x4091, 0x8123, 0x812345, 0x4091a2b3, 0x81234567
    ];
    immutable int[] octets = [0, 1, 1, 1, 2, 2, 2, 3, 4, 4];
    foreach (index, width; widths)
    {
        assert(cast(uint) probe.bitResult(width) == bits[index]);
        assert(probe.lastOutputLength == octets[index]);
    }
}
