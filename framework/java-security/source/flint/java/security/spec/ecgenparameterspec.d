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
// ECGenParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.ECGenParameterSpec`.
module flint.java.security.spec.ecgenparameterspec;

import flint.java.security.spec.namedparameterspec : NamedParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.ECGenParameterSpec sha256:ddac4cc12960762f49e117207001680f1b4e29cd0b2e765768c0278bebbfe614
/// This immutable class specifies the set of parameters used for generating elliptic curve (EC) domain parameters.
class ECGenParameterSpec : NamedParameterSpec
{
    /// Creates a parameter specification for EC parameter generation using a standard (or predefined) name `stdName` in
    /// order to generate the corresponding (precomputed) elliptic curve domain parameters. For the list of supported
    /// names, please consult the documentation of the provider whose implementation will be used.
    this(string stdName)
    {
        super(stdName);
    }
}
// port:end
