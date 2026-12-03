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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/interfaces/
// DSAPrivateKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.DSAPrivateKey`.
module flint.java.security.interfaces.dsaprivatekey;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.dsakey : DSAKey;
import flint.java.security.privatekey : PrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.DSAPrivateKey sha256:50b1cb4d1ea5feb7f8bd9644aa43e666af5821847e2f7d80d4c8ca849fc8985a
/// The standard interface to a DSA private key. DSA (Digital Signature Algorithm) is defined in NIST's FIPS-186.
interface DSAPrivateKey : DSAKey, PrivateKey
{
    /// The class fingerprint that is set to indicate serialization compatibility with a previous version of the class.
    enum long serialVersionUID = 7_776_497_482_533_790_279L;

    /// Returns the value of the private key, `x`.
    BigInteger getX();
}
// port:end
