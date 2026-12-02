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

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.ExemptionMechanismSpi sha256:530d7163fcd891889d1563a37526ec7e479fcbcd6904632f9b2a651b4c208d76
/// This class defines the Service Provider Interface (SPI) for the `ExemptionMechanism` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a particular exemption mechanism.
abstract class ExemptionMechanismSpi
{
    /// Returns the length in bytes that an output buffer would need to be in order to hold the result of the next `int)
    /// engineGenExemptionBlob` operation, given the input length `inputLen` (in bytes). The actual output length of the
    /// next `int) engineGenExemptionBlob` call may be smaller than the length returned by this method.
    protected abstract int engineGetOutputSize(int inputLen);

    /// Generates the exemption mechanism key blob.
    protected abstract byte[] engineGenExemptionBlob();

    /// Generates the exemption mechanism key blob, and stores the result in the `output` buffer, starting at
    /// `outputOffset` inclusive. If the `output` buffer is too small to hold the result, a `ShortBufferException` is
    /// thrown. In this case, repeat this call with a larger output buffer. Use `engineGetOutputSize` to determine how
    /// big the output buffer should be.
    protected abstract int engineGenExemptionBlob(byte[] output, int outputOffset);

    // port:pending javax.crypto.ExemptionMechanismSpi#engineInit(Key): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.ExemptionMechanismSpi#engineInit(Key,AlgorithmParameterSpec): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.ExemptionMechanismSpi#engineInit(Key,AlgorithmParameters): type java.security.Key is not mapped to a D symbol
}
// port:end
