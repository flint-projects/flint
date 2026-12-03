/*
 * Copyright (c) 2020, Oracle and/or its affiliates. All rights reserved.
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
// EdECPublicKeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.EdECPublicKeySpec`.
module flint.java.security.spec.edecpublickeyspec;

import flint.java.security.spec.edecpoint : EdECPoint;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.spec.namedparameterspec : NamedParameterSpec;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EdECPublicKeySpec sha256:86e928fb95f4d5e983051386c7383c79b04f09f4916b07bd648365bd2e7f0a18
/// A class representing elliptic curve public keys as defined in <a href="https://tools.ietf.org/html/rfc8032">RFC
/// 8032: Edwards-Curve Digital Signature Algorithm (EdDSA)</a>, including the curve and other algorithm parameters. The
/// public key is a point on the curve, which is represented using an `EdECPoint`.
final class EdECPublicKeySpec : KeySpec
{
    private NamedParameterSpec params;
    private EdECPoint point;

    /// Construct a public key spec using the supplied parameters and point.
    this(NamedParameterSpec params, EdECPoint point)
    {
        // port:body java.security.spec.EdECPublicKeySpec#<init>(NamedParameterSpec,EdECPoint)
        assert(0, "port:body java.security.spec.EdECPublicKeySpec#<init>(NamedParameterSpec,EdECPoint)");
        // port:end-body
    }

    /// Get the algorithm parameters that define the curve and other settings.
    NamedParameterSpec getParams() pure nothrow @nogc
    {
        return this.params;
    }

    /// Get the point representing the public key.
    EdECPoint getPoint() pure nothrow @nogc
    {
        return this.point;
    }
}
// port:end
