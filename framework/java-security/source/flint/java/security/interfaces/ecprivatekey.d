/*
 * Copyright (c) 2003, 2022, Oracle and/or its affiliates. All rights reserved.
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
// ECPrivateKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.ECPrivateKey`.
module flint.java.security.interfaces.ecprivatekey;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.eckey : ECKey;
import flint.java.security.privatekey : PrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.ECPrivateKey sha256:8f3275844b10f021977ab7f94bffd6e6d06b20b098e796b793006f022a4a06f8
/// The interface to an elliptic curve (EC) private key.
interface ECPrivateKey : PrivateKey, ECKey
{
    /// The class fingerprint that is set to indicate serialization compatibility.
    enum long serialVersionUID = -7_896_394_956_925_609_184L;

    /// Returns the private value S.
    BigInteger getS();
}
// port:end
