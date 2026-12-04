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
// KeyPairGeneratorSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyPairGeneratorSpi`.
module flint.java.security.keypairgeneratorspi;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.keypair : KeyPair;
import flint.java.security.securerandom : SecureRandom;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyPairGeneratorSpi sha256:6f5a5ec704f8bcbe74040f5ef7b9db98ac4bea4cc7fc5ed98a7df39cd08cc6e5
/// This class defines the Service Provider Interface (SPI) for the `KeyPairGenerator` class, which is used to generate
/// pairs of public and private keys. All the abstract methods in this class must be implemented by each cryptographic
/// service provider who wishes to supply the implementation of a key pair generator for a particular algorithm. In case
/// the client does not explicitly initialize the `KeyPairGenerator` (via a call to an `initialize` method), each
/// provider must supply (and document) a default initialization. See the Keysize Restriction sections of the {@extLink
/// security_guide_jdk_providers JDK Providers} document for information on the KeyPairGenerator defaults used by JDK
/// providers. However, note that defaults may vary across different providers. Additionally, the default value for a
/// provider may change in a future version. Therefore, it is recommended to explicitly initialize the
/// `KeyPairGenerator` instead of relying on provider-specific defaults.
abstract class KeyPairGeneratorSpi
{
    /// Initializes the key pair generator for a certain keysize, using the default parameter set.
    abstract void initialize(int keysize, SecureRandom random);

    /// Initializes the key pair generator using the specified parameter set and user-provided source of randomness.
    /// This concrete method has been added to this previously-defined abstract class. (For backwards compatibility, it
    /// cannot be abstract.) It may be overridden by a provider to initialize the key pair generator. Such an override
    /// is expected to throw an `InvalidAlgorithmParameterException` if a parameter is inappropriate for this key pair
    /// generator. If this method is not overridden, it always throws an `UnsupportedOperationException`.
    void initialize(AlgorithmParameterSpec params, SecureRandom random)
    {
        // port:translated java.security.KeyPairGeneratorSpi#initialize(AlgorithmParameterSpec,SecureRandom): B11
        throw new UnsupportedOperationException();
    }

    /// Generates a key pair. Unless an initialization method is called using a KeyPairGenerator interface,
    /// algorithm-specific defaults will be used. This will generate a new key pair every time it is called.
    abstract KeyPair generateKeyPair();
}

@("port:oracle java.security.KeyPairGeneratorSpi#initialize(AlgorithmParameterSpec,SecureRandom)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, KeyPairGeneratorSpi)];
    storage[] = __traits(initSymbol, KeyPairGeneratorSpi)[];
    auto self = cast(KeyPairGeneratorSpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.KeyPairGeneratorSpi.initialize(cast(AlgorithmParameterSpec) null,
                cast(SecureRandom) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(self.KeyPairGeneratorSpi.initialize(cast(AlgorithmParameterSpec) null,
                    new SecureRandom()));
            assert(threw!UnsupportedOperationException(thrown));
        }
    }
}
// port:end
