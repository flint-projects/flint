/*
 * Copyright (c) 2018, 2022, Oracle and/or its affiliates. All rights reserved.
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
// NamedParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.NamedParameterSpec`.
module flint.java.security.spec.namedparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.NamedParameterSpec sha256:10f0ece55f3c268a5a37ed22ef27291455de7b33801944dd1d3651ad5f6d013f
/// This class is used to specify any algorithm parameters that are determined by a standard name. This class also holds
/// constants for standard parameter set names. The names of these constants exactly match the corresponding parameter
/// set name. For example, NamedParameterSpec.X25519 represents the parameter set identified by the string "X25519".
/// These strings are defined in the <a href= "{@docRoot}/../specs/security/standard-names.html#parameterspec-names">
/// Java Security Standard Algorithm Names Specification</a>.
class NamedParameterSpec : AlgorithmParameterSpec
{
    private string name;

    /// Creates a parameter specification using a standard (or predefined) name `stdName`. For the list of supported
    /// names, please consult the documentation of the provider whose implementation will be used.
    this(string stdName)
    {
        // port:body java.security.spec.NamedParameterSpec#<init>(String)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (stdName is null)
            throw new NullPointerException("stdName must not be null");
        this.name = stdName;
        // port:end-body
    }

    /// Returns the standard name that determines the algorithm parameters.
    string getName() const pure nothrow @nogc
    {
        return this.name;
    }

    // port:pending java.security.spec.NamedParameterSpec#ED25519: a constant whose initializer is not a literal

    // port:pending java.security.spec.NamedParameterSpec#ED448: a constant whose initializer is not a literal

    // port:pending java.security.spec.NamedParameterSpec#X25519: a constant whose initializer is not a literal

    // port:pending java.security.spec.NamedParameterSpec#X448: a constant whose initializer is not a literal
}
// port:end
