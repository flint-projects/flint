/*
 * Copyright (c) 2018, Oracle and/or its affiliates. All rights reserved.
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
// XECPublicKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.XECPublicKeySpec`.
module flint.java.security.spec.xecpublickeyspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.XECPublicKeySpec sha256:756c5dad45944cba38efde548117c67f957bff0e952c5e9eaa273fb0d9fd549f
/// A class representing elliptic curve public keys as defined in RFC 7748, including the curve and other algorithm
/// parameters. The public key is a particular point on the curve, which is represented using only its u-coordinate. A
/// u-coordinate is an element of the field of integers modulo some value that is determined by the algorithm
/// parameters. This field element is represented by a BigInteger which may hold any value. That is, the BigInteger is
/// not restricted to the range of canonical field elements.
class XECPublicKeySpec : KeySpec
{
    private AlgorithmParameterSpec params;
    private BigInteger u;

    /// Construct a public key spec using the supplied parameters and u coordinate.
    this(AlgorithmParameterSpec params, BigInteger u) pure
    {
        // port:translated java.security.spec.XECPublicKeySpec#<init>(AlgorithmParameterSpec,BigInteger): B2 B3 B9 B18
        if (params is null)
            throw new NullPointerException("params must not be null");
        if (u is null)
            throw new NullPointerException("u must not be null");
        this.params = params;
        this.u = u;
    }

    /// Get the algorithm parameters that define the curve and other settings.
    AlgorithmParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }

    /// Get the u coordinate of the point.
    BigInteger getU() pure nothrow @nogc
    {
        return this.u;
    }
}

@("port:oracle java.security.spec.XECPublicKeySpec#<init>(AlgorithmParameterSpec,BigInteger)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new XECPublicKeySpec(cast(AlgorithmParameterSpec) null, cast(BigInteger) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
