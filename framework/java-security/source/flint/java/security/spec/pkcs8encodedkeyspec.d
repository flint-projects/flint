/*
 * Copyright (c) 1997, 2017, Oracle and/or its affiliates. All rights reserved.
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
// PKCS8EncodedKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.PKCS8EncodedKeySpec`.
module flint.java.security.spec.pkcs8encodedkeyspec;

import flint.java.security.spec.encodedkeyspec : EncodedKeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.PKCS8EncodedKeySpec sha256:f00c57c3d9186c8352e6d377b33a92a9cf028d15f8cb78a550a7820f8acfa720
/// This class represents the ASN.1 encoding of a private key, encoded according to the ASN.1 type `PrivateKeyInfo`. The
/// `PrivateKeyInfo` syntax is defined in the PKCS#8 standard as follows: PrivateKeyInfo ::= SEQUENCE { version Version,
/// privateKeyAlgorithm PrivateKeyAlgorithmIdentifier, privateKey PrivateKey, attributes [0] IMPLICIT Attributes
/// OPTIONAL } Version ::= INTEGER PrivateKeyAlgorithmIdentifier ::= AlgorithmIdentifier PrivateKey ::= OCTET STRING
/// Attributes ::= SET OF Attribute
class PKCS8EncodedKeySpec : EncodedKeySpec
{
    /// Creates a new `PKCS8EncodedKeySpec` with the given encoded key.
    this(byte[] encodedKey)
    {
        super(encodedKey);
    }

    /// Creates a new `PKCS8EncodedKeySpec` with the given encoded key and algorithm. This constructor is useful when
    /// subsequent callers of the `PKCS8EncodedKeySpec` object might not know the algorithm of the private key.
    this(byte[] encodedKey, string algorithm)
    {
        super(encodedKey, algorithm);
    }

    /// Returns the key bytes, encoded according to the PKCS #8 standard.
    override byte[] getEncoded()
    {
        // port:body java.security.spec.PKCS8EncodedKeySpec#getEncoded()
        return super.getEncoded();
        // port:end-body
    }

    /// Returns the name of the encoding format associated with this key specification.
    override final string getFormat() pure nothrow @nogc
    {
        // port:translated java.security.spec.PKCS8EncodedKeySpec#getFormat(): B1 B2
        return "PKCS#8";
    }
}

@("port:oracle java.security.spec.PKCS8EncodedKeySpec#getFormat()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, PKCS8EncodedKeySpec)];
    storage[] = __traits(initSymbol, PKCS8EncodedKeySpec)[];
    auto self = cast(PKCS8EncodedKeySpec) storage.ptr; // no constructor: the body never reads it
    assert(self.PKCS8EncodedKeySpec.getFormat() == "PKCS#8");
}
// port:end
