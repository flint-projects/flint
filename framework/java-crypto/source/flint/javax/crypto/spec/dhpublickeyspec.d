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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// DHPublicKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DHPublicKeySpec`.
module flint.javax.crypto.spec.dhpublickeyspec;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DHPublicKeySpec sha256:664a4c04ba06bee3b99d9816f919bc230c0d429aa8707bb70ebd9ed2bf29783f
/// This class specifies a Diffie-Hellman public key with its associated parameters. Note that this class does not
/// perform any validation on specified parameters. Thus, the specified values are returned directly even if they are
/// null.
class DHPublicKeySpec : KeySpec
{
    private BigInteger y;
    private BigInteger p;
    private BigInteger g;

    /// Constructor that takes a public value y, a prime modulus p, and a base generator g.
    this(BigInteger y, BigInteger p, BigInteger g)
    {
        this.y = y;
        this.p = p;
        this.g = g;
    }

    /// Returns the public value y.
    BigInteger getY() pure nothrow @nogc
    {
        return this.y;
    }

    /// Returns the prime modulus p.
    BigInteger getP() pure nothrow @nogc
    {
        return this.p;
    }

    /// Returns the base generator g.
    BigInteger getG() pure nothrow @nogc
    {
        return this.g;
    }
}
// port:end
