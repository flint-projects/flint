/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// DSAPublicKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.DSAPublicKey`.
module flint.java.security.interfaces.dsapublickey;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.dsakey : DSAKey;
import flint.java.security.publickey : PublicKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.DSAPublicKey sha256:96580a76c22fe08141150d37061df3d76a334b0d9b188e9c0f51398480082de9
/// The interface to a DSA public key. DSA (Digital Signature Algorithm) is defined in NIST's FIPS-186.
interface DSAPublicKey : DSAKey, PublicKey
{
    /// The class fingerprint that is set to indicate serialization compatibility with a previous version of the class.
    enum long serialVersionUID = 1_234_526_332_779_022_332L;

    /// Returns the value of the public key, `y`.
    BigInteger getY();
}
// port:end
