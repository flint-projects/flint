/*
 * Copyright (c) 2018, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/interfaces/
// XECPrivateKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.XECPrivateKey`.
module flint.java.security.interfaces.xecprivatekey;

import flint.java.security.privatekey : PrivateKey;
import flint.java.security.interfaces.xeckey : XECKey;
import flint.java.util.optional : Optional;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.XECPrivateKey sha256:b5f3d37abd042c17e19cae24f3004a1e23fff49ab3598cee710bfdd9577e7027
/// An interface for an elliptic curve private key as defined by RFC 7748. These keys are distinct from the keys
/// represented by `ECPrivateKey`, and they are intended for use with algorithms based on RFC 7748 such as the XDH
/// `KeyAgreement` algorithm. An XEC private key is an encoded scalar value as described in RFC 7748. The decoding
/// procedure defined in this RFC includes an operation that forces certain bits of the key to either 1 or 0. This
/// operation is known as "pruning" or "clamping" the private key. Arrays returned by this interface are unpruned, and
/// implementations will need to prune the array before using it in any numerical operations.
interface XECPrivateKey : XECKey, PrivateKey
{
    /// Get the scalar value encoded as an unpruned byte array. A new copy of the array is returned each time this
    /// method is called.
    Optional!(byte[]) getScalar();
}
// port:end
