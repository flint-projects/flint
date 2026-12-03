/*
 * Copyright (c) 1998, 2024, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// SecretKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.SecretKeySpec`.
module flint.javax.crypto.spec.secretkeyspec;

import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.javax.crypto.secretkey : SecretKey;
import flint.java.internal.arrays : checkIndex;
import flint.java.internal.arrays : checkSize;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.SecretKeySpec sha256:05387673230a7ae0608c3817e9ea9aea276f6fb5e484fd71fa17f026595247f7
/// This class specifies a secret key in a provider-independent fashion. It can be used to construct a SecretKey from a
/// byte array, without having to go through a (provider-based) SecretKeyFactory. This class is only useful for raw
/// secret keys that can be represented as a byte array and have no key parameters associated with them, e.g., DES or
/// Triple DES keys.
class SecretKeySpec : KeySpec, SecretKey
{
    mixin JavaObject;

    private byte[] key;
    private string algorithm;

    /// Constructs a secret key from the given byte array. This constructor does not check if the given bytes indeed
    /// specify a secret key of the specified algorithm. For example, if the algorithm is DES, this constructor does not
    /// check if key is 8 bytes long, and also does not check for weak or semi-weak keys. In order for those checks to
    /// be performed, an algorithm-specific key specification class (in this case: `DESKeySpec`) should be used.
    this(byte[] key, string algorithm)
    {
        // port:body javax.crypto.spec.SecretKeySpec#<init>(byte[],String)
        const errMsg = doSanityCheck(key, algorithm);
        if (errMsg !is null)
            throw new IllegalArgumentException(errMsg);
        this.key = key.dup;
        this.algorithm = algorithm;
        // port:end-body
    }

    /// Constructs a secret key from the given byte array, using the first len bytes of key, starting at offset
    /// inclusive. The bytes that constitute the secret key are those between key[offset] and key[offset+len-1]
    /// inclusive. This constructor does not check if the given bytes indeed specify a secret key of the specified
    /// algorithm. For example, if the algorithm is DES, this constructor does not check if key is 8 bytes long, and
    /// also does not check for weak or semi-weak keys. In order for those checks to be performed, an algorithm-specific
    /// key specification class (in this case: `DESKeySpec`) must be used.
    this(byte[] key, int offset, int len, string algorithm)
    {
        // port:body javax.crypto.spec.SecretKeySpec#<init>(byte[],int,int,String)
        if (key is null || algorithm is null)
            throw new IllegalArgumentException("Missing argument");
        if (key.length == 0)
            throw new IllegalArgumentException("Empty key");
        if (offset < 0)
            throw new ArrayIndexOutOfBoundsException("offset is negative");
        if (len < 0)
            throw new ArrayIndexOutOfBoundsException("len is negative");
        if (cast(long) key.length - offset < len)
            throw new IllegalArgumentException("Invalid offset/length combination");
        this.key = key[offset .. offset + len].dup;
        this.algorithm = algorithm;
        // port:end-body
    }

    /// Returns the name of the algorithm associated with this secret key.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns the name of the encoding format for this secret key.
    string getFormat()
    {
        // port:translated javax.crypto.spec.SecretKeySpec#getFormat(): B1 B2
        return "RAW";
    }

    /// Returns the key material of this secret key.
    byte[] getEncoded()
    {
        // port:body javax.crypto.spec.SecretKeySpec#getEncoded()
        return this.key.dup;
        // port:end-body
    }

    /// Calculates a hash code value for the object. Objects that are equal will also have the same hashcode.
    int hashCode()
    {
        // port:body javax.crypto.spec.SecretKeySpec#hashCode()
        int retval = 0;
        for (int i = 1; i < this.key.length; i++)
            retval += this.key[i] * i;
        // String.equalsIgnoreCase and toLowerCase(Locale.ENGLISH).hashCode(), with ASCII case folding; the hash runs
        // over UTF-16 code units, as Java's does.
        static bool sameIgnoringCase(string left, string right) pure nothrow @nogc
        {
            if (left.length != right.length)
                return false;
            foreach (index, ch; left)
                if ((ch | (ch >= 'A' && ch <= 'Z' ? 0x20 : 0)) != (right[index] | (right[index] >= 'A'
                        && right[index] <= 'Z' ? 0x20 : 0)))
                    return false;
            return true;
        }

        static int lowerHash(string text) pure
        {
            int hash;
            foreach (wchar unit; text)
                hash = 31 * hash + (unit >= 'A' && unit <= 'Z' ? unit + 32 : unit);
            return hash;
        }

        if (sameIgnoringCase(this.algorithm, "TripleDES"))
            return retval ^ lowerHash("desede");
        return retval ^ lowerHash(this.algorithm);
        // port:end-body
    }

    /// Tests for equality between the specified object and this object. Two SecretKeySpec objects are considered equal
    /// if they are both SecretKey instances which have the same case-insensitive algorithm name and key encoding.
    bool equals(Object other)
    {
        // port:body javax.crypto.spec.SecretKeySpec#equals(Object)
        import flint.javax.crypto.secretkey : SecretKey;

        static bool sameIgnoringCase(string left, string right) pure nothrow @nogc
        {
            if (left.length != right.length)
                return false;
            foreach (index, ch; left)
                if ((ch | (ch >= 'A' && ch <= 'Z' ? 0x20 : 0)) != (right[index] | (right[index] >= 'A'
                        && right[index] <= 'Z' ? 0x20 : 0)))
                    return false;
            return true;
        }

        if (this is other)
            return true;
        auto that = cast(SecretKey) other;
        if (that is null)
            return false;
        const thatAlg = that.getAlgorithm();
        if (thatAlg is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        if (!sameIgnoringCase(thatAlg, this.algorithm))
        {
            // "DESede" and "TripleDES" name the same algorithm.
            const desede = sameIgnoringCase(thatAlg, "DESede") && sameIgnoringCase(this.algorithm, "TripleDES");
            const tripleDes = sameIgnoringCase(thatAlg, "TripleDES") && sameIgnoringCase(this.algorithm, "DESede");
            if (!desede && !tripleDes)
                return false;
        }
        auto thatKey = that.getEncoded();
        scope (exit)
            thatKey[] = 0;
        // MessageDigest.isEqual: a length-independent, constant-time comparison.
        if (thatKey is null)
            return false;
        int result = this.key.length == thatKey.length ? 0 : 1;
        foreach (index, value; this.key)
            result |= value ^ (thatKey.length == 0 ? 0 : thatKey[index % thatKey.length]);
        return result == 0;
        // port:end-body
    }

    /// Clear the key bytes inside.
    package void clear()
    {
        // port:body javax.crypto.spec.SecretKeySpec#clear()
        this.key[] = 0;
        // port:end-body
    }

    private static string doSanityCheck(byte[] key, string algorithm)
    {
        // port:body javax.crypto.spec.SecretKeySpec#doSanityCheck(byte[],String)
        string errMsg = null;
        if (key is null || algorithm is null)
            errMsg = "Missing argument";
        else if (key.length == 0)
            errMsg = "Empty key";
        return errMsg;
        // port:end-body
    }

    // port:pending javax.crypto.spec.SecretKeySpec#readObject(ObjectInputStream): type java.io.ObjectInputStream is excluded (jvm-platform)
}

@("port:oracle javax.crypto.spec.SecretKeySpec#getFormat()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, SecretKeySpec)];
    storage[] = __traits(initSymbol, SecretKeySpec)[];
    auto self = cast(SecretKeySpec) storage.ptr; // no constructor: the body never reads it
    assert(self.SecretKeySpec.getFormat() == "RAW");
}
// port:end
