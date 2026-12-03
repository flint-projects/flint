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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/spec/
// EllipticCurve.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.EllipticCurve`.
module flint.java.security.spec.ellipticcurve;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.ecfield : ECField;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EllipticCurve sha256:b5251e2d8670ed9b8b890eccb54a6dd67155297359a2c7d4476b8ec32d36fd7f
/// This immutable class holds the necessary values needed to represent an elliptic curve.
class EllipticCurve
{
    mixin JavaObject;

    private ECField field;
    private BigInteger a;
    private BigInteger b;
    private byte[] seed;

    private static void checkValidity(ECField field, BigInteger c, string cName)
    {
        // port:body java.security.spec.EllipticCurve#checkValidity(ECField,BigInteger,String)
        assert(0, "port:body java.security.spec.EllipticCurve#checkValidity(ECField,BigInteger,String)");
        // port:end-body
    }

    /// Creates an elliptic curve with the specified elliptic field `field` and the coefficients `a` and `b`.
    this(ECField field, BigInteger a, BigInteger b)
    {
        this(field, a, b, null);
    }

    /// Creates an elliptic curve with the specified elliptic field `field`, the coefficients `a` and `b`, and the
    /// `seed` used for curve generation.
    this(ECField field, BigInteger a, BigInteger b, byte[] seed)
    {
        // port:body java.security.spec.EllipticCurve#<init>(ECField,BigInteger,BigInteger,byte[])
        assert(0, "port:body java.security.spec.EllipticCurve#<init>(ECField,BigInteger,BigInteger,byte[])");
        // port:end-body
    }

    /// Returns the finite field `field` that this elliptic curve is over.
    ECField getField() pure nothrow @nogc
    {
        return this.field;
    }

    /// Returns the first coefficient `a` of the elliptic curve.
    BigInteger getA() pure nothrow @nogc
    {
        return this.a;
    }

    /// Returns the second coefficient `b` of the elliptic curve.
    BigInteger getB() pure nothrow @nogc
    {
        return this.b;
    }

    /// Returns the seeding bytes `seed` used during curve generation. May be null if not specified.
    byte[] getSeed()
    {
        // port:translated java.security.spec.EllipticCurve#getSeed(): B1 B2 B3 B5 B7 B12 B31 B32
        if (seed is null)
            return null;
        else
            return seed.dup;
    }

    /// Compares this elliptic curve for equality with the specified object.
    bool equals(Object other)
    {
        // port:body java.security.spec.EllipticCurve#equals(Object)
        assert(0, "port:body java.security.spec.EllipticCurve#equals(Object)");
        // port:end-body
    }

    /// Returns a hash code value for this elliptic curve.
    int hashCode()
    {
        // port:body java.security.spec.EllipticCurve#hashCode()
        assert(0, "port:body java.security.spec.EllipticCurve#hashCode()");
        // port:end-body
    }
}
// port:end
