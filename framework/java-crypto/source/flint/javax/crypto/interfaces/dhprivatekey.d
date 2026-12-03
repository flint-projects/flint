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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/interfaces/
// DHPrivateKey.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.interfaces.DHPrivateKey`.
module flint.javax.crypto.interfaces.dhprivatekey;

import flint.java.math.biginteger : BigInteger;
import flint.javax.crypto.interfaces.dhkey : DHKey;
import flint.java.security.privatekey : PrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.interfaces.DHPrivateKey sha256:8d391ea81e7ebd2eba68c27fd7fc2ee989127c0bc8a2fc2c4472dde8120c2400
/// The interface to a Diffie-Hellman private key.
interface DHPrivateKey : DHKey, PrivateKey
{
    /// The class fingerprint that is set to indicate serialization compatibility since J2SE 1.4.
    enum long serialVersionUID = 2_211_791_113_380_396_553L;

    /// Returns the private value, x.
    BigInteger getX();
}
// port:end
