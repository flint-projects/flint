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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// KeyFactorySpi.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyFactorySpi`.
module flint.java.security.keyfactoryspi;

import flint.java.security.key : Key;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyFactorySpi sha256:2f1f22f7a8969c02db84124453c024bb471afb0ade96d2d332377f2d7635af7c
/// This class defines the Service Provider Interface (SPI) for the `KeyFactory` class. All the abstract methods in this
/// class must be implemented by each cryptographic service provider who wishes to supply the implementation of a key
/// factory for a particular algorithm. <P> Key factories are used to convert <I>keys</I> (opaque cryptographic keys of
/// type `Key`) into <I>key specifications</I> (transparent representations of the underlying key material), and vice
/// versa. <P> Key factories are bidirectional. That is, they allow you to build an opaque key object from a given key
/// specification (key material), or to retrieve the underlying key material of a key object in a suitable format. <P>
/// Multiple compatible key specifications may exist for the same key. For example, a DSA public key may be specified
/// using `DSAPublicKeySpec` or `X509EncodedKeySpec`. A key factory can be used to translate between compatible key
/// specifications. <P> A provider should document all the key specifications supported by its key factory.
abstract class KeyFactorySpi
{
    /// Generates a public key object from the provided key specification (key material).
    protected abstract PublicKey engineGeneratePublic(KeySpec keySpec);

    /// Generates a private key object from the provided key specification (key material).
    protected abstract PrivateKey engineGeneratePrivate(KeySpec keySpec);

    /// Translates a key object, whose provider may be unknown or potentially untrusted, into a corresponding key object
    /// of this key factory.
    protected abstract Key engineTranslateKey(Key key);

    // port:pending java.security.KeyFactorySpi#engineGetKeySpec(Key,Class): a generic virtual method (R27: D templates are not virtual)
}
// port:end
