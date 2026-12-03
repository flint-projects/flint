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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// AlgorithmParametersSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.AlgorithmParametersSpi`.
module flint.java.security.algorithmparametersspi;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.AlgorithmParametersSpi sha256:02e11a03f0a1387241eb636f62ec5e922593811e3c3712ccce65025fcede2627
/// This class defines the Service Provider Interface (SPI) for the `AlgorithmParameters` class, which is used to manage
/// algorithm parameters. All the abstract methods in this class must be implemented by each cryptographic service
/// provider who wishes to supply parameter management for a particular algorithm.
abstract class AlgorithmParametersSpi
{
    /// Initializes this parameters object using the parameters specified in `paramSpec`.
    protected abstract void engineInit(AlgorithmParameterSpec paramSpec);

    /// Imports the specified parameters and decodes them according to the primary decoding format for parameters. The
    /// primary decoding format for parameters is ASN.1, if an ASN.1 specification for this type of parameters exists.
    protected abstract void engineInit(byte[] params);

    /// Imports the parameters from `params` and decodes them according to the specified decoding format. If `format` is
    /// `null`, the primary decoding format for parameters is used. The primary decoding format is ASN.1, if an ASN.1
    /// specification for these parameters exists.
    protected abstract void engineInit(byte[] params, string format);

    /// Returns the parameters in their primary encoding format. The primary encoding format for parameters is ASN.1, if
    /// an ASN.1 specification for this type of parameters exists.
    protected abstract byte[] engineGetEncoded();

    /// Returns the parameters encoded in the specified format. If `format` is `null`, the primary encoding format for
    /// parameters is used. The primary encoding format is ASN.1, if an ASN.1 specification for these parameters exists.
    protected abstract byte[] engineGetEncoded(string format);

    /// Returns a formatted string describing the parameters.
    protected abstract string engineToString();

    // port:pending java.security.AlgorithmParametersSpi#engineGetParameterSpec(Class): a generic virtual method (R27: D templates are not virtual)
}
// port:end
