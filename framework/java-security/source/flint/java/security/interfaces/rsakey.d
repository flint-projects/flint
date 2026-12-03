/*
 * Copyright (c) 1999, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/interfaces/
// RSAKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.RSAKey`.
module flint.java.security.interfaces.rsakey;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.math.biginteger : BigInteger;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.RSAKey sha256:ac5deb494bce1656832020b936b833836610479b44d75952e0e91e8289e776bb
/// The interface to a public or private key in <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a>
/// standard, such as those for RSA, or RSASSA-PSS algorithms.
interface RSAKey
{
    /// Returns the modulus.
    BigInteger getModulus();

    /// Returns the parameters associated with this key. The parameters are optional and may be either explicitly
    /// specified or implicitly created during key pair generation.
    AlgorithmParameterSpec getParams();

    /// R3: implementors mix the default methods in with `mixin RSAKey.Defaults;`.
    mixin template Defaults()
    {
        /// Returns the parameters associated with this key. The parameters are optional and may be either explicitly
        /// specified or implicitly created during key pair generation.
        AlgorithmParameterSpec getParams()
        {
            // port:body java.security.interfaces.RSAKey#getParams()
            assert(0, "port:body java.security.interfaces.RSAKey#getParams()");
            // port:end-body
        }
    }
}
// port:end
