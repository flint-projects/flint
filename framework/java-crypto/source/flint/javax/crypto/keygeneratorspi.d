/*
 * Copyright (c) 1997, 2020, Oracle and/or its affiliates. All rights reserved.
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
// KeyGeneratorSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.KeyGeneratorSpi`.
module flint.javax.crypto.keygeneratorspi;

import flint.java.security.securerandom : SecureRandom;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.KeyGeneratorSpi sha256:b4bcdd623cfba648a5bcaa978241b8ed0490f70ad7111364caed3c129d628e9a
/// This class defines the Service Provider Interface (SPI) for the `KeyGenerator` class. All the abstract methods in
/// this class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// key generator for a particular algorithm. In case the client does not explicitly initialize the KeyGenerator (via a
/// call to an `init` method), each provider must supply (and document) a default initialization. See the Keysize
/// Restriction sections of the {@extLink security_guide_jdk_providers JDK Providers} document for information on the
/// KeyGenerator defaults used by JDK providers. However, note that defaults may vary across different providers.
/// Additionally, the default value for a provider may change in a future version. Therefore, it is recommended to
/// explicitly initialize the KeyGenerator instead of relying on provider-specific defaults.
abstract class KeyGeneratorSpi
{
    /// Initializes the key generator.
    protected abstract void engineInit(SecureRandom random);

    /// Initializes this key generator for a certain keysize, using the given source of randomness.
    protected abstract void engineInit(int keysize, SecureRandom random);

    // port:pending javax.crypto.KeyGeneratorSpi#engineGenerateKey(): type javax.crypto.SecretKey is not mapped to a D symbol

    // port:pending javax.crypto.KeyGeneratorSpi#engineInit(AlgorithmParameterSpec,SecureRandom): type java.security.spec.AlgorithmParameterSpec is not mapped to a D symbol
}
// port:end
