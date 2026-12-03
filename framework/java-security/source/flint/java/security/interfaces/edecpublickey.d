/*
 * Copyright (c) 2020, Oracle and/or its affiliates. All rights reserved.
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
// EdECPublicKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.EdECPublicKey`.
module flint.java.security.interfaces.edecpublickey;

import flint.java.security.interfaces.edeckey : EdECKey;
import flint.java.security.spec.edecpoint : EdECPoint;
import flint.java.security.publickey : PublicKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.EdECPublicKey sha256:bc95a88f67766c5e6dfc37eee827492d06c51f92cdbb12685a4d795c6908125b
/// An interface for an elliptic curve public key as defined by <a href="https://tools.ietf.org/html/rfc8032">RFC 8032:
/// Edwards-Curve Digital Signature Algorithm (EdDSA)</a>. These keys are distinct from the keys represented by
/// `ECPublicKey`, and they are intended for use with algorithms based on RFC 8032 such as the EdDSA `Signature`
/// algorithm. An Edwards-Curve public key is a point on the curve, which is represented using an EdECPoint.
interface EdECPublicKey : EdECKey, PublicKey
{
    /// Get the point representing the public key.
    EdECPoint getPoint();
}
// port:end
