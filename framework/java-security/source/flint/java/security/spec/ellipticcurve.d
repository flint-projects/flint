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

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EllipticCurve sha256:98f7c45c500cc053e493da09fe14d62317ded80e61dd7f61a2e56403dc60b7bb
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
        // Java checks a coefficient against an ECFieldFp's prime or an ECFieldF2m's degree and nothing for any other field.
        // Flint ports neither class, so no field is one of them and no coefficient is checked.
        return;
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
        if (field is null)
            throw new NullPointerException("field is null");
        if (a is null)
            throw new NullPointerException("first coefficient is null");
        if (b is null)
            throw new NullPointerException("second coefficient is null");
        checkValidity(field, a, "first coefficient");
        checkValidity(field, b, "second coefficient");
        this.field = field;
        this.a = a;
        this.b = b;
        this.seed = seed is null ? null : seed.dup;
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
        import flint.engine.aot.objects : objectEquals;

        if (this is other)
            return true;
        auto that = cast(EllipticCurve) other;
        return that !is null && objectEquals(cast(Object) field, cast(Object) that.field)
            && a.equals(that.a) && b.equals(that.b);
        // port:end-body
    }

    /// Returns a hash code value for this elliptic curve.
    int hashCode()
    {
        // port:body java.security.spec.EllipticCurve#hashCode()
        import flint.engine.aot.objects : objectToHash;

        // Java's `field.hashCode() << 6 + (a.hashCode() << 4) + (b.hashCode() << 2)`: + binds tighter than <<, so the sum is
        // the shift distance, of which Java uses the low five bits.
        const distance = 6 + (a.hashCode() << 4) + (b.hashCode() << 2);
        return cast(int) objectToHash(cast(Object) field) << (distance & 31);
        // port:end-body
    }
}

@("port:oracle java.security.spec.EllipticCurve#checkValidity(ECField,BigInteger,String)")
unittest
{
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "a");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "abc");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "ABC");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "a-b");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "rwx");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "rw-r--r--");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "0");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "123");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "-1");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, " ");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "\u00E9t\u00E9");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "\U0001F600");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, "\uFFFD");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, " is too large");
    EllipticCurve.checkValidity(cast(ECField) null, cast(BigInteger) null, " is negative");
}

@("port:oracle java.security.spec.EllipticCurve#equals(Object)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new EllipticCurve(cast(ECField) null, cast(BigInteger) null,
                cast(BigInteger) null).equals(null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.spec.EllipticCurve#hashCode()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new EllipticCurve(cast(ECField) null, cast(BigInteger) null,
                cast(BigInteger) null).hashCode());
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
