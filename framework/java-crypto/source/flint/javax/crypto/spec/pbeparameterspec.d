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
// PBEParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.PBEParameterSpec`.
module flint.javax.crypto.spec.pbeparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.PBEParameterSpec sha256:7374d50206fb64e773fd16a24a1fde896803b3a94eaab04e85abff4a00a0c648
/// This class specifies the set of parameters used with password-based encryption (PBE), as defined in the <a
/// href="http://www.ietf.org/rfc/rfc2898.txt">PKCS #5</a> standard.
class PBEParameterSpec : AlgorithmParameterSpec
{
    private byte[] salt;
    private int iterationCount;
    private AlgorithmParameterSpec paramSpec = null;

    /// Constructs a parameter set for password-based encryption as defined in the PKCS #5 standard.
    this(byte[] salt, int iterationCount)
    {
        // port:body javax.crypto.spec.PBEParameterSpec#<init>(byte,int)
        assert(0, "port:body javax.crypto.spec.PBEParameterSpec#<init>(byte,int)");
        // port:end-body
    }

    /// Constructs a parameter set for password-based encryption as defined in the PKCS #5 standard.
    this(byte[] salt, int iterationCount, AlgorithmParameterSpec paramSpec)
    {
        // port:body javax.crypto.spec.PBEParameterSpec#<init>(byte,int,AlgorithmParameterSpec)
        assert(0, "port:body javax.crypto.spec.PBEParameterSpec#<init>(byte,int,AlgorithmParameterSpec)");
        // port:end-body
    }

    /// Returns the salt.
    byte[] getSalt()
    {
        // port:body javax.crypto.spec.PBEParameterSpec#getSalt()
        assert(0, "port:body javax.crypto.spec.PBEParameterSpec#getSalt()");
        // port:end-body
    }

    /// Returns the iteration count.
    int getIterationCount() const pure nothrow @nogc
    {
        return this.iterationCount;
    }

    /// Returns the cipher algorithm parameter specification.
    AlgorithmParameterSpec getParameterSpec() pure nothrow @nogc
    {
        return this.paramSpec;
    }
}
// port:end
