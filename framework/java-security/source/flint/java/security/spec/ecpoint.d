/*
 * Copyright (c) 2003, 2019, Oracle and/or its affiliates. All rights reserved.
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
// ECPoint.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.ECPoint`.
module flint.java.security.spec.ecpoint;

import flint.java.math.biginteger : BigInteger;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.ECPoint sha256:92b9a65a54e551ef0738be88cc95076a76442acc527637af000812370e71b79c
/// This immutable class represents a point on an elliptic curve (EC) in affine coordinates. Other coordinate systems
/// can extend this class to represent this point in other coordinates.
class ECPoint
{
    private BigInteger x;
    private BigInteger y;

    private this()
    {
        this.x = null;
        this.y = null;
    }

    /// Creates an ECPoint from the specified affine x-coordinate `x` and affine y-coordinate `y`.
    this(BigInteger x, BigInteger y) pure
    {
        // port:translated java.security.spec.ECPoint#<init>(BigInteger,BigInteger): B2 B3 B5 B7 B9 B11
        if ((x is null) || (y is null))
        {
            throw new NullPointerException("affine coordinate x or y is null");
        }
        this.x = x;
        this.y = y;
    }

    /// Returns the affine x-coordinate `x`. Note: POINT_INFINITY has a null affine x-coordinate.
    BigInteger getAffineX() pure nothrow @nogc
    {
        return this.x;
    }

    /// Returns the affine y-coordinate `y`. Note: POINT_INFINITY has a null affine y-coordinate.
    BigInteger getAffineY() pure nothrow @nogc
    {
        return this.y;
    }

    // port:pending java.security.spec.ECPoint#POINT_INFINITY: a constant whose initializer is not a literal

    // port:pending java.security.spec.ECPoint#equals(Object): the body is not written yet (--strip-pending)

    // port:pending java.security.spec.ECPoint#hashCode(): the body is not written yet (--strip-pending)
}

@("port:oracle java.security.spec.ECPoint#<init>(BigInteger,BigInteger)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(new ECPoint(cast(BigInteger) null, cast(BigInteger) null))));
}
// port:end
