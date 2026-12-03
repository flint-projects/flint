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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/KeyPair.java.
module flint.java.security.keypair;

import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;

@safe:

/// A holder for a key pair (a public key and a private key). It doesn't enforce any security, and should be treated
/// like a private key when it's created.
final class KeyPair
{
    private PublicKey publicKey;
    private PrivateKey privateKey;

    /// Constructs a key pair from the given public key and private key; either may be null.
    this(PublicKey publicKey, PrivateKey privateKey) pure nothrow @nogc
    {
        this.publicKey = publicKey;
        this.privateKey = privateKey;
    }

    /// The public key of this key pair.
    PublicKey getPublic() pure nothrow @nogc
    {
        return publicKey;
    }

    /// The private key of this key pair.
    PrivateKey getPrivate() pure nothrow @nogc
    {
        return privateKey;
    }
}

@("KeyPair: returns the keys it holds")
unittest
{
    auto pair = new KeyPair(null, null);
    assert(pair.getPublic() is null && pair.getPrivate() is null);
}
