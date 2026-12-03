/*
 * Copyright (c) 2022, Oracle and/or its affiliates. All rights reserved.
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
// EdDSAParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.EdDSAParameterSpec`.
module flint.java.security.spec.eddsaparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.util : Optional;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.EdDSAParameterSpec sha256:742f0522f960b058e1f2f977482fe2d82a0c4dc0b2b1d0f258caf670694f9130
/// A class used to specify EdDSA signature and verification parameters. All algorithm modes in <a
/// href="https://tools.ietf.org/html/rfc8032">RFC 8032: Edwards-Curve Digital Signature Algorithm (EdDSA)</a> can be
/// specified using combinations of the settings in this class. If prehash is true, then the mode is Ed25519ph or
/// Ed448ph Otherwise, if a context is present, the mode is Ed25519ctx or Ed448 Otherwise, the mode is Ed25519 or Ed448
class EdDSAParameterSpec : AlgorithmParameterSpec
{
    private bool prehash;
    private byte[] context;

    /// Construct an `EdDSAParameterSpec` by specifying whether the prehash mode is used. No context is provided so this
    /// constructor specifies a mode in which the context is null. Note that this mode may be different from the mode in
    /// which an empty array is used as the context.
    this(bool prehash)
    {
        this.prehash = prehash;
        this.context = null;
    }

    /// Construct an `EdDSAParameterSpec` by specifying a context and whether the prehash mode is used. The context may
    /// not be null, but it may be an empty array. The mode used when the context is an empty array may not be the same
    /// as the mode used when the context is absent.
    this(bool prehash, byte[] context)
    {
        // port:body java.security.spec.EdDSAParameterSpec#<init>(boolean,byte)
        assert(0, "port:body java.security.spec.EdDSAParameterSpec#<init>(boolean,byte)");
        // port:end-body
    }

    /// Get whether the prehash mode is specified.
    bool isPrehash() const pure nothrow @nogc
    {
        return this.prehash;
    }

    /// Get the context that the signature will use.
    Optional!(byte[]) getContext()
    {
        // port:body java.security.spec.EdDSAParameterSpec#getContext()
        assert(0, "port:body java.security.spec.EdDSAParameterSpec#getContext()");
        // port:end-body
    }
}
// port:end
