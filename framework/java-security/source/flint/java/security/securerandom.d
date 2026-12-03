/*
 * Copyright (c) 1996, 2023, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/SecureRandom.java.
module flint.java.security.securerandom;

import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.ffi.random : NativeRandom, RandomStatus;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.providerexception : ProviderException;
import flint.java.util.random.random : Random;

@safe:

/// Java SecureRandom backed by the pinned OpenSSL provider.
class SecureRandom : Random
{
    private NativeRandom random;
    private immutable string algorithm;

    this()
    {
        this(null, "NativePRNG", false);
    }

    this(scope const(byte)[] seed)
    {
        this(seed, "NativePRNG", false);
    }

    private this(scope const(byte)[] seed, string name, bool fromFactory)
    {
        super(0L);
        algorithm = fromFactory || typeid(this) is typeid(SecureRandom) ? name : "unknown";

        const status = random.initialize();
        if (fromFactory && status == RandomStatus.unavailable)
            rejectAlgorithm(name);
        requireRandomSuccess(status);

        scope (failure)
            random.close();
        if (seed.length != 0)
            requireRandomSuccess(random.supplement(seed));
    }

    static SecureRandom getInstance(string algorithm)
    {
        if (!equalsAlgorithm(algorithm, "drbg") && !equalsAlgorithm(algorithm, "nativeprng"))
            rejectAlgorithm(algorithm);
        return new SecureRandom(null, algorithm, true);
    }

    string getAlgorithm()
    {
        return algorithm;
    }

    void setSeed(scope const(byte)[] seed)
    {
        if (seed.length != 0)
            requireRandomSuccess(random.supplement(seed));
    }

    override void setSeed(long seed)
    {
        if (seed == 0)
            return;
        byte[8] bytes;
        auto bits = cast(ulong) seed;
        foreach (ref value; bytes)
        {
            value = cast(byte) bits;
            bits >>= 8;
        }
        setSeed(bytes[]);
    }

    override void nextBytes(scope byte[] output)
    {
        if (output.length != 0)
            requireRandomSuccess(random.nextBytes(output));
    }

    protected final override int next(int numBits)
    {
        assert(numBits >= 0 && numBits <= 32);
        const length = (numBits + 7) / 8;
        byte[4] bytes;
        nextBytes(bytes[0 .. length]);

        uint bits;
        foreach (value; bytes[0 .. length])
            bits = (bits << 8) | cast(ubyte) value;
        return cast(int)(bits >> (length * 8 - numBits));
    }

    byte[] generateSeed(int numBytes)
    {
        return getSeed(numBytes);
    }

    static byte[] getSeed(int numBytes)
    {
        if (numBytes < 0)
            throw new IllegalArgumentException("numBytes cannot be negative");
        auto output = new byte[numBytes];
        requireRandomSuccess(NativeRandom.generateSeed(output));
        return output;
    }
}

private void requireRandomSuccess(RandomStatus status)
{
    if (status != RandomStatus.ok)
        throw new ProviderException("OpenSSL SecureRandom provider failed");
}

// The built-in names contain only lowercase ASCII letters here.
private bool equalsAlgorithm(scope const(char)[] left, scope const(char)[] lowercase) pure nothrow @nogc
{
    if (left.length != lowercase.length)
        return false;
    foreach (index, value; left)
        if ((value | 0x20) != lowercase[index])
            return false;
    return true;
}

private void rejectAlgorithm(string name)
{
    throw new NoSuchAlgorithmException(name ~ " SecureRandom not available");
}
