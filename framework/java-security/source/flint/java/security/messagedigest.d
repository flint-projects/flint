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
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.digestexception : DigestException;
import flint.java.security.ffi.digest : DigestAlgorithm, DigestStatus, NativeDigest;
import flint.java.security.messagedigestspi : MessageDigestSpi;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.providerexception : ProviderException;
import std.ascii : toLower;

@safe:

/// A streaming digest with update, finalization, and reset.
abstract class MessageDigest : MessageDigestSpi
{
    private immutable string algorithm;

    protected this(string algorithm)
    {
        this.algorithm = algorithm;
    }

    /// Create a digest for a standard Java algorithm name or a recognized alias.
    static MessageDigest getInstance(string algorithm)
    {
        DigestAlgorithm selected;
        if (!lookupAlgorithm(algorithm, selected))
            throw new NoSuchAlgorithmException(algorithm ~ " MessageDigest not available");
        return new OpenSslMessageDigest(algorithm, selected);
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

private struct AlgorithmNames
{
    string name;
    string aliasName;
    string oid;
    DigestAlgorithm algorithm;
}

private immutable AlgorithmNames[] standardNames = [
    AlgorithmNames("MD5", null, "1.2.840.113549.2.5", DigestAlgorithm.md5),
    AlgorithmNames("SHA-1", "SHA1", "1.3.14.3.2.26", DigestAlgorithm.sha1),
    AlgorithmNames("SHA-224", "SHA224", "2.16.840.1.101.3.4.2.4", DigestAlgorithm.sha224),
    AlgorithmNames("SHA-256", "SHA256", "2.16.840.1.101.3.4.2.1", DigestAlgorithm.sha256),
    AlgorithmNames("SHA-384", "SHA384", "2.16.840.1.101.3.4.2.2", DigestAlgorithm.sha384),
    AlgorithmNames("SHA-512", "SHA512", "2.16.840.1.101.3.4.2.3", DigestAlgorithm.sha512),
    AlgorithmNames("SHA-512/224", "SHA512/224", "2.16.840.1.101.3.4.2.5",
            DigestAlgorithm.sha512_224),
    AlgorithmNames("SHA-512/256", "SHA512/256", "2.16.840.1.101.3.4.2.6", DigestAlgorithm.sha512_256),
    AlgorithmNames("SHA3-224", null, "2.16.840.1.101.3.4.2.7", DigestAlgorithm.sha3_224),
    AlgorithmNames("SHA3-256", null, "2.16.840.1.101.3.4.2.8", DigestAlgorithm.sha3_256),
    AlgorithmNames("SHA3-384", null, "2.16.840.1.101.3.4.2.9", DigestAlgorithm.sha3_384),
    AlgorithmNames("SHA3-512", null, "2.16.840.1.101.3.4.2.10", DigestAlgorithm.sha3_512),
];

private bool lookupAlgorithm(scope const(char)[] name, out DigestAlgorithm selected) pure nothrow @nogc
{
    if (equalsAscii(name, "SHA"))
    {
        selected = DigestAlgorithm.sha1;
        return true;
    }
    const oid = name.length > 4 && equalsAscii(name[0 .. 4], "OID.") ? name[4 .. $] : name;
    foreach (entry; standardNames)
    {
        if (equalsAscii(name, entry.name) || (entry.aliasName !is null && equalsAscii(name,
                entry.aliasName)) || oid == entry.oid)
        {
            selected = entry.algorithm;
            return true;
        }
    }
    return false;
}

private bool equalsAscii(scope const(char)[] left, scope const(char)[] right) pure nothrow @nogc
{
    if (left.length != right.length)
        return false;
    foreach (i, ch; left)
        if (toLower(ch) != toLower(right[i]))
            return false;
    return true;
}
