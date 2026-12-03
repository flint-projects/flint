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
// X509EncodedKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.X509EncodedKeySpec`.
module flint.java.security.spec.x509encodedkeyspec;

import flint.java.security.spec.encodedkeyspec : EncodedKeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.X509EncodedKeySpec sha256:c9dd651cee09cca47d7236c5af0b843acc15fe11c8c77dc336fd6141940f00ac
/// This class represents the ASN.1 encoding of a public key, encoded according to the ASN.1 type
/// `SubjectPublicKeyInfo`. The `SubjectPublicKeyInfo` syntax is defined in the X.509 standard as follows:
/// SubjectPublicKeyInfo ::= SEQUENCE { algorithm AlgorithmIdentifier, subjectPublicKey BIT STRING }
class X509EncodedKeySpec : EncodedKeySpec
{
    /// Creates a new `X509EncodedKeySpec` with the given encoded key.
    this(byte[] encodedKey)
    {
        super(encodedKey);
    }

    /// Creates a new `X509EncodedKeySpec` with the given encoded key. This constructor is useful when subsequent
    /// callers of the `X509EncodedKeySpec` object might not know the algorithm of the key.
    this(byte[] encodedKey, string algorithm)
    {
        super(encodedKey, algorithm);
    }

    /// Returns the key bytes, encoded according to the X.509 standard.
    override byte[] getEncoded()
    {
        // port:body java.security.spec.X509EncodedKeySpec#getEncoded()
        return super.getEncoded();
        // port:end-body
    }

    /// Returns the name of the encoding format associated with this key specification.
    override final string getFormat() pure nothrow @nogc
    {
        // port:translated java.security.spec.X509EncodedKeySpec#getFormat(): B1 B2
        return "X.509";
    }
}

@("port:oracle java.security.spec.X509EncodedKeySpec#getFormat()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, X509EncodedKeySpec)];
    storage[] = __traits(initSymbol, X509EncodedKeySpec)[];
    auto self = cast(X509EncodedKeySpec) storage.ptr; // no constructor: the body never reads it
    assert(self.X509EncodedKeySpec.getFormat() == "X.509");
}
// port:end
