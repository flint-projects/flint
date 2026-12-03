/*
 * Copyright (c) 1999, 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// ExemptionMechanismSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.ExemptionMechanismSpi`.
module flint.javax.crypto.exemptionmechanismspi;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.key : Key;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.ExemptionMechanismSpi sha256:0dadd334dee560a23c1972e8dd3339dd487d02a0ba6ba8e251bf29474a0bce8f
/// This class defines the Service Provider Interface (SPI) for the `ExemptionMechanism` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a particular exemption mechanism.
abstract class ExemptionMechanismSpi
{
    /// Returns the length in bytes that an output buffer would need to be in order to hold the result of the next `int)
    /// engineGenExemptionBlob` operation, given the input length `inputLen` (in bytes). The actual output length of the
    /// next `int) engineGenExemptionBlob` call may be smaller than the length returned by this method.
    protected abstract int engineGetOutputSize(int inputLen);

    /// Initializes this exemption mechanism with a key. If this exemption mechanism requires any algorithm parameters
    /// that cannot be derived from the given `key`, the underlying exemption mechanism implementation is supposed to
    /// generate the required parameters itself (using provider-specific default values); in the case that algorithm
    /// parameters must be specified by the caller, an `InvalidKeyException` is raised.
    protected abstract void engineInit(Key key);

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is null, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    protected abstract void engineInit(Key key, AlgorithmParameterSpec params);

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is null, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    protected abstract void engineInit(Key key, AlgorithmParameters params);

    /// Generates the exemption mechanism key blob.
    protected abstract byte[] engineGenExemptionBlob();

    /// Generates the exemption mechanism key blob, and stores the result in the `output` buffer, starting at
    /// `outputOffset` inclusive. If the `output` buffer is too small to hold the result, a `ShortBufferException` is
    /// thrown. In this case, repeat this call with a larger output buffer. Use `engineGetOutputSize` to determine how
    /// big the output buffer should be.
    protected abstract int engineGenExemptionBlob(byte[] output, int outputOffset);
}
// port:end
