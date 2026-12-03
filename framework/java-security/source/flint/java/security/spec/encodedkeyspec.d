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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/spec/
// EncodedKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.EncodedKeySpec`.
module flint.java.security.spec.encodedkeyspec;

import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EncodedKeySpec sha256:331943028e2d4a324ad64b4d9149055f82121dd9e643629c7ad65c61022edef2
/// This class represents a public or private key in encoded format.
abstract class EncodedKeySpec : KeySpec
{
    private byte[] encodedKey;
    private string algorithmName;

    /// Creates a new `EncodedKeySpec` with the given encoded key.
    this(byte[] encodedKey)
    {
        // port:body java.security.spec.EncodedKeySpec#<init>(byte)
        import flint.java.internal.nullcheck : throwNullPointerException;

        if (encodedKey is null)
            throwNullPointerException();
        this.encodedKey = encodedKey.dup;
        // port:end-body
    }

    /// Creates a new `EncodedKeySpec` with the given encoded key. This constructor is useful when subsequent callers of
    /// the `EncodedKeySpec` object might not know the algorithm of the key.
    protected this(byte[] encodedKey, string algorithm)
    {
        // port:body java.security.spec.EncodedKeySpec#<init>(byte,String)
        import flint.java.internal.nullcheck : throwNullPointerException;
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("algorithm name may not be null");
        if (algorithm.length == 0)
            throw new IllegalArgumentException("algorithm name " ~ "may not be empty");
        if (encodedKey is null)
            throwNullPointerException();
        this.encodedKey = encodedKey.dup;
        this.algorithmName = algorithm;
        // port:end-body
    }

    /// Returns the name of the algorithm of the encoded key.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithmName;
    }

    /// Returns the encoded key.
    byte[] getEncoded()
    {
        // port:body java.security.spec.EncodedKeySpec#getEncoded()
        return this.encodedKey.dup;
        // port:end-body
    }

    /// Returns the name of the encoding format associated with this key specification. If the opaque representation of
    /// a key (see `Key`) can be transformed (see `KeyFactory`) into this key specification (or a subclass of it),
    /// `getFormat` called on the opaque key returns the same value as the `getFormat` method of this key specification.
    abstract string getFormat();

    /// Clear the encoding inside.
    package void clear()
    {
        // port:body java.security.spec.EncodedKeySpec#clear()
        this.encodedKey[] = 0;
        // port:end-body
    }
}
// port:end
