/*
 * Copyright (c) 1997, 2025, Oracle and/or its affiliates. All rights reserved.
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
// KeyAgreementSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.KeyAgreementSpi`.
module flint.javax.crypto.keyagreementspi;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.KeyAgreementSpi sha256:34a9c761c5f85ed3a23e57756c94d04c72d744ebe208aefcc0be5f7a7f19c89e
/// This class defines the Service Provider Interface (SPI) for the `KeyAgreement` class. All the abstract methods in
/// this class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// particular key agreement algorithm. The keys involved in establishing a shared secret are created by one of the key
/// generators (`KeyPairGenerator` or `KeyGenerator`), a `KeyFactory`, or as a result from an intermediate phase of the
/// key agreement protocol (`boolean) engineDoPhase`). For each of the correspondents in the key exchange,
/// `engineDoPhase` needs to be called. For example, if the key exchange is with one other party, `engineDoPhase` needs
/// to be called once, with the `lastPhase` flag set to `true`. If the key exchange is with two other parties,
/// `engineDoPhase` needs to be called twice, the first time setting the `lastPhase` flag to `false`, and the second
/// time setting it to `true`. There may be any number of parties involved in a key exchange.
abstract class KeyAgreementSpi
{
    /// Generates the shared secret and returns it in a new buffer. This method resets this `KeyAgreementSpi` object to
    /// the state that it was in after the most recent call to one of the `init` methods. After a call to
    /// `generateSecret`, the object can be reused for further key agreement operations by calling `doPhase` to supply
    /// new keys, and then calling `generateSecret` to produce a new secret. In this case, the private information and
    /// algorithm parameters supplied to `init` will be used for multiple key agreement operations. The `init` method
    /// can be called after `generateSecret` to change the private information used in subsequent operations.
    protected abstract byte[] engineGenerateSecret();

    /// Generates the shared secret, and places it into the buffer `sharedSecret`, beginning at `offset` inclusive. If
    /// the `sharedSecret` buffer is too small to hold the result, a `ShortBufferException` is thrown. In this case,
    /// this call should be repeated with a larger output buffer. This method resets this `KeyAgreementSpi` object to
    /// the state that it was in after the most recent call to one of the `init` methods. After a call to
    /// `generateSecret`, the object can be reused for further key agreement operations by calling `doPhase` to supply
    /// new keys, and then calling `generateSecret` to produce a new secret. In this case, the private information and
    /// algorithm parameters supplied to `init` will be used for multiple key agreement operations. The `init` method
    /// can be called after `generateSecret` to change the private information used in subsequent operations.
    protected abstract int engineGenerateSecret(byte[] sharedSecret, int offset);

    // port:pending javax.crypto.KeyAgreementSpi#engineDoPhase(Key,boolean): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.KeyAgreementSpi#engineGenerateSecret(String): type javax.crypto.SecretKey is not mapped to a D symbol

    // port:pending javax.crypto.KeyAgreementSpi#engineInit(Key,AlgorithmParameterSpec,SecureRandom): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.KeyAgreementSpi#engineInit(Key,SecureRandom): type java.security.Key is not mapped to a D symbol
}
// port:end
