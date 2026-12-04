/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// PBEKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.PBEKeySpec`.
module flint.javax.crypto.spec.pbekeyspec;

import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.PBEKeySpec sha256:a37e9337c8436759cff37e977259a86c44979387f5e48a6056c61930d26858fa
/// A user-chosen password that can be used with password-based encryption (PBE). The password can be viewed as some
/// kind of raw key material, from which the encryption mechanism that uses it derives a cryptographic key. Different
/// PBE mechanisms may consume different bits of each password character. For example, the PBE mechanism defined in <a
/// href="http://www.ietf.org/rfc/rfc2898.txt"> PKCS #5</a> looks at only the low order 8 bits of each character,
/// whereas PKCS #12 looks at all 16 bits of each character. You convert the password characters to a PBE key by
/// creating an instance of the appropriate secret-key factory. For example, a secret-key factory for PKCS #5 will
/// construct a PBE key from only the low order 8 bits of each password character, whereas a secret-key factory for PKCS
/// #12 will take all 16 bits of each character. Also note that this class stores passwords as char arrays instead of
/// String objects (which would seem more logical), because the String class is immutable and there is no way to
/// overwrite its internal value when the password stored in it is no longer needed. Hence, this class requests the
/// password as a char array, so it can be overwritten when done.
class PBEKeySpec : KeySpec
{
    private wchar[] password;
    private byte[] salt = null;
    private int iterationCount = 0;
    private int keyLength = 0;

    /// Constructor that takes a password. An empty char[] is used if null is specified. Note: password is cloned before
    /// it is stored in the new PBEKeySpec object.
    this(wchar[] password)
    {
        // port:body javax.crypto.spec.PBEKeySpec#<init>(char[])
        this.password = password.length == 0 ? (new wchar[1])[0 .. 0] : password.dup; // a non-null empty array
        // port:end-body
    }

    /// Constructor that takes a password, salt, iteration count, and to-be-derived key length for generating PBEKey of
    /// variable-key-size PBE ciphers. An empty char[] is used if null is specified for password. Note: the password and
    /// salt are cloned before they are stored in the new PBEKeySpec object.
    this(wchar[] password, byte[] salt, int iterationCount, int keyLength)
    {
        // port:body javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int,int)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        this.password = password.length == 0 ? (new wchar[1])[0 .. 0] : password.dup; // a non-null empty array
        if (salt is null)
            throw new NullPointerException("the salt parameter " ~ "must be non-null");
        else if (salt.length == 0)
            throw new IllegalArgumentException("the salt parameter " ~ "must not be empty");
        else
            this.salt = salt.dup;
        if (iterationCount <= 0)
            throw new IllegalArgumentException("invalid iterationCount value");
        if (keyLength <= 0)
            throw new IllegalArgumentException("invalid keyLength value");
        this.iterationCount = iterationCount;
        this.keyLength = keyLength;
        // port:end-body
    }

    /// Constructor that takes a password, salt, iteration count for generating PBEKey of fixed-key-size PBE ciphers. An
    /// empty char[] is used if null is specified for password. Note: the password and salt are cloned before they are
    /// stored in the new PBEKeySpec object.
    this(wchar[] password, byte[] salt, int iterationCount)
    {
        // port:body javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        this.password = password.length == 0 ? (new wchar[1])[0 .. 0] : password.dup; // a non-null empty array
        if (salt is null)
            throw new NullPointerException("the salt parameter " ~ "must be non-null");
        else if (salt.length == 0)
            throw new IllegalArgumentException("the salt parameter " ~ "must not be empty");
        else
            this.salt = salt.dup;
        if (iterationCount <= 0)
            throw new IllegalArgumentException("invalid iterationCount value");
        this.iterationCount = iterationCount;
        // port:end-body
    }

    /// Clears the internal copy of the password.
    final void clearPassword()
    {
        // port:body javax.crypto.spec.PBEKeySpec#clearPassword()
        if (password !is null)
        {
            password[] = ' ';
            password = null;
        }
        // port:end-body
    }

    /// Returns a copy of the password. Note: this method returns a copy of the password. It is the caller's
    /// responsibility to zero out the password information after it is no longer needed.
    final wchar[] getPassword()
    {
        // port:body javax.crypto.spec.PBEKeySpec#getPassword()
        if (password is null)
            throw new IllegalStateException("password has been cleared");
        return password.length == 0 ? (new wchar[1])[0 .. 0] : password.dup;
        // port:end-body
    }

    /// Returns a copy of the salt or null if not specified. Note: this method should return a copy of the salt. It is
    /// the caller's responsibility to zero out the salt information after it is no longer needed.
    final byte[] getSalt()
    {
        // port:body javax.crypto.spec.PBEKeySpec#getSalt()
        return salt !is null ? salt.dup : null;
        // port:end-body
    }

    /// Returns the iteration count or 0 if not specified.
    final int getIterationCount() const pure nothrow @nogc
    {
        return this.iterationCount;
    }

    /// Returns the to-be-derived key length or 0 if not specified. Note: this is used to indicate the preference on key
    /// length for variable-key-size ciphers. The actual key size depends on each provider's implementation.
    final int getKeyLength() const pure nothrow @nogc
    {
        return this.keyLength;
    }
}

@("port:oracle javax.crypto.spec.PBEKeySpec#<init>(char[])")
unittest
{
    // R26: 1 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto made = new PBEKeySpec(cast(wchar[])[]);
        assert(made.getIterationCount() == 0);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122]);
        assert(made.getIterationCount() == 0);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65]);
        assert(made.getIterationCount() == 0);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95]);
        assert(made.getIterationCount() == 0);
        assert(made.getKeyLength() == 0);
    }
}

@("port:oracle javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 8 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 29 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], (-1)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2);
        assert(made.getIterationCount() == 2);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 3);
        assert(made.getIterationCount() == 3);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 31);
        assert(made.getIterationCount() == 31);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 32);
        assert(made.getIterationCount() == 32);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 63);
        assert(made.getIterationCount() == 63);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 255);
        assert(made.getIterationCount() == 255);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 256);
        assert(made.getIterationCount() == 256);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 65_536);
        assert(made.getIterationCount() == 65_536);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2_147_483_647);
        assert(made.getIterationCount() == 2_147_483_647);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[
            127, -128
        ], int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 305_419_896);
        assert(made.getIterationCount() == 305_419_896);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[
            0, 1, -1
        ], (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[
            127, -128
        ], (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[1], 1000);
        assert(made.getIterationCount() == 1000);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[], cast(byte[])[127, -128], 63);
        assert(made.getIterationCount() == 63);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[], cast(byte[])[1], 1);
        assert(made.getIterationCount() == 1);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[0, 1, -1], int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[
            127, -128
        ], (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 3);
        assert(made.getIterationCount() == 3);
        assert(made.getKeyLength() == 0);
    }
    {
        auto thrown = collectException(new PBEKeySpec(cast(wchar[])[], cast(byte[])[1], (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[], cast(byte[])[1], 2);
        assert(made.getIterationCount() == 2);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 2_147_483_647);
        assert(made.getIterationCount() == 2_147_483_647);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[0, 1, -1], 32);
        assert(made.getIterationCount() == 32);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 305_419_896);
        assert(made.getIterationCount() == 305_419_896);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 65_536);
        assert(made.getIterationCount() == 65_536);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[0, 1, -1], 255);
        assert(made.getIterationCount() == 255);
        assert(made.getKeyLength() == 0);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[1], 2);
        assert(made.getIterationCount() == 2);
        assert(made.getKeyLength() == 0);
    }
}

@("port:oracle javax.crypto.spec.PBEKeySpec#<init>(char[],byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R26: 10 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 31 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto a1 = cast(wchar[])[122];
        auto a2 = cast(byte[])[1];
        auto a3 = (-1);
        auto a4 = (-1);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2, 2);
        assert(made.getIterationCount() == 2);
        assert(made.getKeyLength() == 2);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 3, 3);
        assert(made.getIterationCount() == 3);
        assert(made.getKeyLength() == 3);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 31, 31);
        assert(made.getIterationCount() == 31);
        assert(made.getKeyLength() == 31);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 32, 32);
        assert(made.getIterationCount() == 32);
        assert(made.getKeyLength() == 32);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 63, 63);
        assert(made.getIterationCount() == 63);
        assert(made.getKeyLength() == 63);
    }
    {
        auto a1 = cast(wchar[])[122];
        auto a2 = cast(byte[])[1];
        auto a3 = (-100);
        auto a4 = (-100);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 255, 255);
        assert(made.getIterationCount() == 255);
        assert(made.getKeyLength() == 255);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 256, 256);
        assert(made.getIterationCount() == 256);
        assert(made.getKeyLength() == 256);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 65_536, 65_536);
        assert(made.getIterationCount() == 65_536);
        assert(made.getKeyLength() == 65_536);
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2_147_483_647, 2_147_483_647);
        assert(made.getIterationCount() == 2_147_483_647);
        assert(made.getKeyLength() == 2_147_483_647);
    }
    {
        auto a1 = cast(wchar[])[45, 95];
        auto a2 = cast(byte[])[127, -128];
        auto a3 = int.min;
        auto a4 = int.min;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 305_419_896, 305_419_896);
        assert(made.getIterationCount() == 305_419_896);
        assert(made.getKeyLength() == 305_419_896);
    }
    {
        auto a1 = cast(wchar[])[97, 122, 65];
        auto a2 = cast(byte[])[0, 1, -1];
        auto a3 = (-305_419_896);
        auto a4 = (-305_419_896);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 3, 65_535);
        assert(made.getIterationCount() == 3);
        assert(made.getKeyLength() == 65_535);
    }
    {
        auto a1 = cast(wchar[])[45, 95];
        auto a2 = cast(byte[])[0, 1, -1];
        auto a3 = 7;
        auto a4 = (-1);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = cast(wchar[])[97, 122, 65];
        auto a2 = cast(byte[])[1];
        auto a3 = (-305_419_896);
        auto a4 = 100;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = cast(wchar[])[122];
        auto a2 = cast(byte[])[0, 1, -1];
        auto a3 = 2;
        auto a4 = (-1);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = cast(wchar[])[97, 122, 65];
        auto a2 = cast(byte[])[127, -128];
        auto a3 = (-1);
        auto a4 = 256;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[1], 3, 255);
        assert(made.getIterationCount() == 3);
        assert(made.getKeyLength() == 255);
    }
    {
        auto a1 = cast(wchar[])[45, 95];
        auto a2 = cast(byte[])[0, 1, -1];
        auto a3 = (-100);
        auto a4 = 256;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = cast(wchar[])[97, 122, 65];
        auto a2 = cast(byte[])[1];
        auto a3 = int.min;
        auto a4 = 100;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = cast(wchar[])[45, 95];
        auto a2 = cast(byte[])[1];
        auto a3 = 65_535;
        auto a4 = 0;
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[127, -128], 2, 305_419_896);
        assert(made.getIterationCount() == 2);
        assert(made.getKeyLength() == 305_419_896);
    }
    {
        auto a1 = cast(wchar[])[45, 95];
        auto a2 = cast(byte[])[0, 1, -1];
        auto a3 = 1;
        auto a4 = (-305_419_896);
        auto thrown = collectException(new PBEKeySpec(a1, a2, a3, a4));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.crypto.spec.PBEKeySpec#clearPassword()")
unittest
{
    // R26: 2 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2, 2).clearPassword();
    new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 3, 3).clearPassword();
    new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 31, 31).clearPassword();
    new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 32, 32).clearPassword();
    new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 63, 63).clearPassword();
    new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 255, 255).clearPassword();
    new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 256, 256).clearPassword();
    new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 65_536, 65_536).clearPassword();
    new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2_147_483_647, 2_147_483_647).clearPassword();
    new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 305_419_896, 305_419_896).clearPassword();
    new PBEKeySpec(cast(wchar[])[], cast(byte[])[1], 100, 1).clearPassword();
    new PBEKeySpec(cast(wchar[])[122], cast(byte[])[127, -128], 3, 1).clearPassword();
    new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 100, 256).clearPassword();
    new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 65_536, 2_147_483_647).clearPassword();
}

@("port:oracle javax.crypto.spec.PBEKeySpec#getPassword()")
unittest
{
    // R26: 3 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2, 2);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 3, 3);
        assert(receiver.getPassword() == cast(wchar[])[45, 95]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 31, 31).getPassword() == cast(wchar[])[
        122
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 32, 32);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 63, 63);
        assert(receiver.getPassword() == cast(wchar[])[45, 95]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 255, 255);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 256, 256);
        assert(receiver.getPassword() == cast(wchar[])[45, 95]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 65_536, 65_536).getPassword() == cast(wchar[])[
        122
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1],
                2_147_483_647, 2_147_483_647);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 305_419_896, 305_419_896);
        assert(receiver.getPassword() == cast(wchar[])[122]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 64, 3);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[0, 1, -1], 255, 1).getPassword() == cast(wchar[])[
        122
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[0, 1, -1], 100, 1);
        assert(receiver.getPassword() == cast(wchar[])[45, 95]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 1000, 10).getPassword() == cast(wchar[])[
        122
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[1], 256, 1000);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    assert(new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[1], 10, 7).getPassword() == cast(wchar[])[
        45, 95
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 305_419_896, 31);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 7, 64).getPassword() == cast(wchar[])[
        122
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 2, 256);
        assert(receiver.getPassword() == cast(wchar[])[97, 122, 65]);
    }
}

@("port:oracle javax.crypto.spec.PBEKeySpec#getSalt()")
unittest
{
    // R26: 5 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 2, 2);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 3, 3);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 31, 31).getSalt() == cast(byte[])[1]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 32, 32);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 63, 63);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 255, 255);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 256, 256);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    assert(new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 65_536, 65_536).getSalt() == cast(byte[])[
        1
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1],
                2_147_483_647, 2_147_483_647);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[1], 305_419_896, 305_419_896);
        assert(receiver.getSalt() == cast(byte[])[1]);
    }
    assert(new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[1], 31, 2_147_483_646).getSalt() == cast(byte[])[
        1
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[122], cast(byte[])[127, -128], 32, 2_147_483_647);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[], cast(byte[])[127, -128], 7, 2_147_483_646);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[127, -128], 65_536, 32);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    assert(new PBEKeySpec(cast(wchar[])[], cast(byte[])[1], 1000, 65_536).getSalt() == cast(byte[])[
        1
    ]);
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[127, -128], 1000, 256);
        assert(receiver.getSalt() == cast(byte[])[127, -128]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[45, 95], cast(byte[])[0, 1, -1], 256, 1000);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    {
        auto receiver = new PBEKeySpec(cast(wchar[])[97, 122, 65], cast(byte[])[0, 1, -1], 65_536, 3);
        assert(receiver.getSalt() == cast(byte[])[0, 1, -1]);
    }
    assert(new PBEKeySpec(cast(wchar[])[], cast(byte[])[0, 1, -1], 3, 31).getSalt() == cast(byte[])[
        0, 1, -1
    ]);
}
// port:end
