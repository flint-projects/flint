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

import flint.java.lang.runtimeexception : IllegalStateException;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.PBEKeySpec sha256:8e76015cedcc2cb2f99a8d0a16695567000a91ff434ed9ed354e6b0f6a0d9fe8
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
        import flint.java.lang.runtimeexception : IllegalArgumentException;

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
        import flint.java.lang.runtimeexception : IllegalArgumentException;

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
// port:end
