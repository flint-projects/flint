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
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.javax.crypto.secretkey : SecretKey;
import flint.java.internal.arrays : checkIndex;
import flint.java.internal.arrays : checkSize;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.SecretKeySpec sha256:1905a318a711d49afddee4dbec235cbfe90ac3499af856a96cc03cfb2e53c43c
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

@("port:oracle javax.crypto.spec.SecretKeySpec#<init>(byte[],String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 16 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "a"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "abc");
        assert(made.getAlgorithm() == "abc");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "ABC");
        assert(made.getAlgorithm() == "ABC");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "a-b");
        assert(made.getAlgorithm() == "a-b");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "rw-r--r--"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "0");
        assert(made.getAlgorithm() == "0");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "123");
        assert(made.getAlgorithm() == "123");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "-1");
        assert(made.getAlgorithm() == "-1");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "\u00E9t\u00E9"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "\U0001F600");
        assert(made.getAlgorithm() == "\U0001F600");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "a");
        assert(made.getAlgorithm() == "a");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "rw-r--r--"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "rw-r--r--");
        assert(made.getAlgorithm() == "rw-r--r--");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "a");
        assert(made.getAlgorithm() == "a");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "rwx"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "abc");
        assert(made.getAlgorithm() == "abc");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "0");
        assert(made.getAlgorithm() == "0");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "\u00E9t\u00E9");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "abc");
        assert(made.getAlgorithm() == "abc");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "a");
        assert(made.getAlgorithm() == "a");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "rwx");
        assert(made.getAlgorithm() == "rwx");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "a");
        assert(made.getAlgorithm() == "a");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "\u00E9t\u00E9");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "ABC"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "rw-r--r--"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], " ");
        assert(made.getAlgorithm() == " ");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "-1");
        assert(made.getAlgorithm() == "-1");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "rw-r--r--");
        assert(made.getAlgorithm() == "rw-r--r--");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "-1");
        assert(made.getAlgorithm() == "-1");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "-1");
        assert(made.getAlgorithm() == "-1");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "\U0001F600");
        assert(made.getAlgorithm() == "\U0001F600");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "abc");
        assert(made.getAlgorithm() == "abc");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], ""))));
    {
        auto made = new SecretKeySpec(cast(byte[])[1], "a-b");
        assert(made.getAlgorithm() == "a-b");
        assert(made.getFormat() == "RAW");
    }
    {
        auto made = new SecretKeySpec(cast(byte[])[0, 1, -1], "\uFFFD");
        assert(made.getAlgorithm() == "\uFFFD");
        assert(made.getFormat() == "RAW");
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], "\uFFFD"))));
    {
        auto made = new SecretKeySpec(cast(byte[])[127, -128], "\uFFFD");
        assert(made.getAlgorithm() == "\uFFFD");
        assert(made.getFormat() == "RAW");
    }
}

@("port:oracle javax.crypto.spec.SecretKeySpec#<init>(byte[],int,int,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 20 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 1, 1, "a"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], (-1), (-1), "abc"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 2, 2, "ABC"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[
        127, -128
    ], 3, 3, "a-b"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 10, 10, "rw-r--r--"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[1], 31, 31, "0"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 32, 32, "123"))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[
        127, -128
    ], 63, 63, "-1"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[], 100, 100, "\u00E9t\u00E9"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], (-100), (-100), "\U0001F600"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], 256, 256, "Missing argument"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[], 65_535, 65_535, "offset is negative"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 65_536, 65_536, "len is negative"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 2_147_483_647,
                2_147_483_647, "Invalid offset/length combination"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], int.min, int.min, ""));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[], (-2_147_483_647), (-2_147_483_647), "abc"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 305_419_896, 305_419_896, "ABC"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], (-305_419_896),
                (-305_419_896), "a-b"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 10, 65_536, "ABC"));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 3, 3, ""))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], int.min, (-100), "ABC"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 32, 2_147_483_646, "\u00E9t\u00E9"));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 1000, 3, "ABC"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], 2_147_483_646, 31, "abc"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 65_535, 256, "\U0001F600"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 100, (-100), "abc"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 63, 305_419_896,
                "Invalid offset/length combination"));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 1, 256, " "))));
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[], 7, 31, "\U0001F600"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 65_536, 32,
                "Invalid offset/length combination"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], 0, 31,
                "Invalid offset/length combination"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 2_147_483_647, 2_147_483_647, ""));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[1], 100, 3, "a-b"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], 65_535, 0, ""));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 100, 7, "abc"))));
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[1], 0, (-1), "Empty key"));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[0, 1, -1], 255, 255, "\uFFFD"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[127, -128], 3, 2, "\uFFFD"));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new SecretKeySpec(cast(byte[])[], 2_147_483_647, (-100), "\uFFFD"));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.crypto.spec.SecretKeySpec#doSanityCheck(byte[],String)")
unittest
{
    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 9 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 15 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "abc") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "ABC") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "a-b") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "0") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "123") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "-1") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "\U0001F600") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "Missing argument") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "123") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "123") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "rwx") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "abc") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "-1") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "-1") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], " ") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "0") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "rw-r--r--") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "ABC") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "abc") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "rw-r--r--") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "123") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[1], "") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "abc") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "rwx") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[127, -128], "Empty key") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "rwx") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "") is null);
    assert(SecretKeySpec.doSanityCheck(cast(byte[])[0, 1, -1], "\uFFFD") is null);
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
