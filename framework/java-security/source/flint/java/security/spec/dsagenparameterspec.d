/*
 * Copyright (c) 2012, 2019, Oracle and/or its affiliates. All rights reserved.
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
// DSAGenParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.DSAGenParameterSpec`.
module flint.java.security.spec.dsagenparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.runtimeexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.DSAGenParameterSpec sha256:d172706ba12066fb1d1d1dadd27ec26ef3fab6e1fee58038027a6e64fb8c4d71
/// This immutable class specifies the set of parameters used for generating DSA parameters as specified in <a
/// href="http://csrc.nist.gov/publications/fips/fips186-3/fips_186-3.pdf">FIPS 186-3 Digital Signature Standard
/// (DSS)</a>.
final class DSAGenParameterSpec : AlgorithmParameterSpec
{
    private int pLen;
    private int qLen;
    private int seedLen;

    /// Creates a domain parameter specification for DSA parameter generation using `primePLen` and `subprimeQLen`. The
    /// value of `subprimeQLen` is also used as the default length of the domain parameter seed in bits.
    this(int primePLen, int subprimeQLen)
    {
        this(primePLen, subprimeQLen, subprimeQLen);
    }

    /// Creates a domain parameter specification for DSA parameter generation using `primePLen`, `subprimeQLen`, and
    /// `seedLen`.
    this(int primePLen, int subprimeQLen, int seedLen)
    {
        // port:body java.security.spec.DSAGenParameterSpec#<init>(int,int,int)
        assert(0, "port:body java.security.spec.DSAGenParameterSpec#<init>(int,int,int)");
        // port:end-body
    }

    /// Returns the desired length of the prime P of the to-be-generated DSA domain parameters in bits.
    int getPrimePLength() const pure nothrow @nogc
    {
        return this.pLen;
    }

    /// Returns the desired length of the sub-prime Q of the to-be-generated DSA domain parameters in bits.
    int getSubprimeQLength() const pure nothrow @nogc
    {
        return this.qLen;
    }

    /// Returns the desired length of the domain parameter seed in bits.
    int getSeedLength() const pure nothrow @nogc
    {
        return this.seedLen;
    }
}
// port:end
