/*
 * Copyright (c) 2023, Oracle and/or its affiliates. All rights reserved.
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
// KEMSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.KEMSpi`.
module flint.javax.crypto.kemspi;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.KEMSpi sha256:4a512e536b5b8b3c5c598a6b42d44ef9ceae18a3cc383eed49e9c60f8c29f118
/// This class defines the Service Provider Interface (SPI) for the `KEM` class. A security provider implements this
/// interface to provide an implementation of a Key Encapsulation Mechanism (KEM) algorithm. A KEM algorithm may support
/// a family of configurations. Each configuration may accept different types of keys, cryptographic primitives, and
/// sizes of shared secrets and key encapsulation messages. A configuration is defined by the KEM algorithm name, the
/// key it uses, and an optional `AlgorithmParameterSpec` argument that is specified when creating an encapsulator or
/// decapsulator. The result of calling `engineNewEncapsulator` or `engineNewDecapsulator` must return an encapsulator
/// or decapsulator that maps to a single configuration, where its `engineSecretSize()` and `engineEncapsulationSize()`
/// methods return constant values. A `KEMSpi` implementation must be immutable. It must be safe to call multiple
/// `engineNewEncapsulator` and `engineNewDecapsulator` methods at the same time. `EncapsulatorSpi` and
/// `DecapsulatorSpi` implementations must also be immutable. It must be safe to invoke multiple `encapsulate` and
/// `decapsulate` methods at the same time. Each invocation of `encapsulate` should generate a new shared secret and key
/// encapsulation message. For example, {@snippet lang = java: public static class MyKEMImpl implements KEMSpi {
interface KEMSpi
{
    // port:pending javax.crypto.KEMSpi#engineNewDecapsulator(PrivateKey,AlgorithmParameterSpec): type javax.crypto.KEMSpi.DecapsulatorSpi is not mapped to a D symbol

    // port:pending javax.crypto.KEMSpi#engineNewEncapsulator(PublicKey,AlgorithmParameterSpec,SecureRandom): type javax.crypto.KEMSpi.EncapsulatorSpi is not mapped to a D symbol

    // port:pending javax.crypto.KEMSpi.DecapsulatorSpi: a nested interface (R13)

    // port:pending javax.crypto.KEMSpi.EncapsulatorSpi: a nested interface (R13)
}
// port:end
