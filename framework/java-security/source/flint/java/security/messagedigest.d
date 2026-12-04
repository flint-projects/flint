/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/MessageDigest.java.
module flint.java.security.messagedigest;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.digestexception : DigestException;
import flint.java.security.ffi.digest : DigestAlgorithm, DigestStatus, NativeDigest;
import flint.java.security.messagedigestspi : MessageDigestSpi;
import flint.java.security.internal.algorithms : ServiceType;
import flint.java.security.internal.getinstance : getService, Service;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.provider : Provider;
import flint.java.security.providerexception : ProviderException;

@safe:

/// A streaming digest with update, finalization, and reset.
abstract class MessageDigest : MessageDigestSpi
{
    private immutable string algorithm;
    private Provider provider;

    protected this(string algorithm)
    {
        this.algorithm = algorithm;
    }

    /// Create a digest for a standard Java algorithm name or a recognized alias (names, aliases and OIDs as Temurin's
    /// SUN provider accepts them).
    static MessageDigest getInstance(string algorithm)
    {
        // A null name is an unknown name here (R26); the provider-qualified overloads throw as Java does.
        return create(algorithm, getService(ServiceType.messageDigest, algorithm.length ? algorithm : ""));
    }

    /// Create a digest from the named provider: `IllegalArgumentException` for a missing provider name,
    /// `NoSuchProviderException` for an unknown one, `NoSuchAlgorithmException` when it lacks the digest.
    static MessageDigest getInstance(string algorithm, string provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return create(algorithm, getService(ServiceType.messageDigest, algorithm, provider));
    }

    /// Create a digest from the specified provider object.
    static MessageDigest getInstance(string algorithm, Provider provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return create(algorithm, getService(ServiceType.messageDigest, algorithm, provider));
    }

    private static MessageDigest create(string algorithm, Service service)
    {
        DigestAlgorithm selected;
        if (!nativeDigest(service.entry.nativeName, selected))
            throw new NoSuchAlgorithmException(algorithm ~ " MessageDigest not available");
        auto digest = new OpenSslMessageDigest(algorithm, selected);
        digest.provider = service.provider;
        return digest;
    }

    /// The provider of this digest.
    final Provider getProvider() pure nothrow @nogc
    {
        return provider;
    }

    /// Compares two digests for equality in time that depends only on the length of `digesta`, as Java's
    /// `MessageDigest.isEqual` does. Two null arrays are equal; one null array equals nothing else.
    static bool isEqual(scope const(byte)[] digesta, scope const(byte)[] digestb) pure nothrow @nogc
    {
        if (digesta is digestb)
            return true;
        if (digesta is null || digestb is null)
            return false;
        if (digestb.length == 0)
            return digesta.length == 0;
        int result = cast(int)(digesta.length - digestb.length);
        foreach (i, value; digesta)
        {
            const indexB = i < digestb.length ? i : 0;
            result |= value ^ digestb[indexB];
        }
        return result == 0;
    }

    void update(byte input)
    {
        engineUpdate(input);
    }

    void update(scope const(byte)[] input, int offset, int length)
    {
        if (!rangeFits(input.length, offset, length))
            throw new IllegalArgumentException("Input buffer too short");
        engineUpdate(input, offset, length);
    }

    void update(scope const(byte)[] input)
    {
        if (input.length > int.max)
            throw new IllegalArgumentException("Input buffer exceeds the Java array length limit");
        engineUpdate(input, 0, cast(int) input.length);
    }

    byte[] digest()
    {
        return engineDigest();
    }

    int digest(scope byte[] output, int offset, int length)
    {
        if (!rangeFits(output.length, offset, length))
            throw new IllegalArgumentException("Output buffer too small for specified offset and length");
        return engineDigest(output, offset, length);
    }

    byte[] digest(scope const(byte)[] input)
    {
        update(input);
        return digest();
    }

    void reset()
    {
        engineReset();
    }

    final string getAlgorithm()
    {
        return algorithm;
    }

    final int getDigestLength()
    {
        return engineGetDigestLength();
    }
}

private bool rangeFits(size_t bufferLength, int offset, int length) pure nothrow @nogc
{
    // Java's signed int subtraction wraps before the bounds comparison.
    return bufferLength <= int.max && cast(int)(cast(uint) bufferLength - cast(uint) offset) >= length;
}

private final class OpenSslMessageDigest : MessageDigest
{
    private NativeDigest digestContext;

    this(string algorithm, DigestAlgorithm selected)
    {
        super(algorithm);
        const status = digestContext.initialize(selected);
        if (status == DigestStatus.unavailable)
            throw new NoSuchAlgorithmException(algorithm ~ " MessageDigest not available");
        requireProviderSuccess(status);
    }

    protected override int engineGetDigestLength()
    {
        return cast(int) digestContext.getDigestLength();
    }

    protected override void engineUpdate(byte input)
    {
        byte[1] one = [input];
        requireProviderSuccess(digestContext.update(one[]));
    }

    protected override void engineUpdate(scope const(byte)[] input, int offset, int length)
    {
        if (length == 0)
            return;
        if (offset < 0 || length < 0)
            throw new IndexOutOfBoundsException("Invalid digest input offset or length");
        const start = cast(size_t) offset;
        const count = cast(size_t) length;
        if (start > input.length || count > input.length - start)
            throw new IndexOutOfBoundsException("Digest input range is out of bounds");
        requireProviderSuccess(digestContext.update(input[start .. start + count]));
    }

    protected override byte[] engineDigest()
    {
        auto result = new byte[digestContext.getDigestLength()];
        requireProviderSuccess(digestContext.finish(result));
        return result;
    }

    protected override int engineDigest(scope byte[] output, int offset, int length)
    {
        const digestLength = engineGetDigestLength();
        if (length < digestLength)
            throw new DigestException("Output length is smaller than the digest");
        if (offset < 0)
            throw new DigestException("Buffer too short to store digest");
        const start = cast(size_t) offset;
        const count = cast(size_t) length;
        if (start > output.length || count > output.length - start)
            throw new DigestException("Buffer too short to store digest");
        requireProviderSuccess(digestContext.finish(output[start .. start + count]));
        return digestLength;
    }

    protected override void engineReset()
    {
        requireProviderSuccess(digestContext.reset());
    }
}

private void requireProviderSuccess(DigestStatus status)
{
    if (status != DigestStatus.ok)
        throw new ProviderException("OpenSSL message digest operation failed");
}

// The NativeDigest algorithm of a table row's OpenSSL digest name.
private bool nativeDigest(scope const(char)[] name, out DigestAlgorithm selected) pure nothrow @nogc
{
    static immutable string[DigestAlgorithm.max + 1] names = [
        "MD5", "SHA1", "SHA2-224", "SHA2-256", "SHA2-384", "SHA2-512", "SHA2-512/224",
        "SHA2-512/256", "SHA3-224", "SHA3-256", "SHA3-384", "SHA3-512",
    ];
    foreach (index, known; names)
    {
        if (known == name)
        {
            selected = cast(DigestAlgorithm) index;
            return true;
        }
    }
    return false;
}
