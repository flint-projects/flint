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
// SecretKeyFactorySpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.SecretKeyFactorySpi`.
module flint.javax.crypto.secretkeyfactoryspi;

import flint.java.security.spec.keyspec : KeySpec;
import flint.javax.crypto.secretkey : SecretKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.SecretKeyFactorySpi sha256:8cf8cc454f3df6c624f723ed870b4e56d40ee6e8a2d20a79be2bd2dca7d44597
/// This class defines the Service Provider Interface (SPI) for the `SecretKeyFactory` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a secret-key factory for a particular algorithm. <P> A provider should document all the key specifications supported
/// by its secret key factory. For example, the DES secret-key factory supplied by the "SunJCE" provider supports
/// `DESKeySpec` as a transparent representation of DES keys, and that provider's secret-key factory for Triple DES keys
/// supports `DESedeKeySpec` as a transparent representation of Triple DES keys.
abstract class SecretKeyFactorySpi
{
    /// Generates a `SecretKey` object from the provided key specification (key material).
    protected abstract SecretKey engineGenerateSecret(KeySpec keySpec);

    /// Translates a key object, whose provider may be unknown or potentially untrusted, into a corresponding key object
    /// of this secret-key factory.
    protected abstract SecretKey engineTranslateKey(SecretKey key);

    // port:pending javax.crypto.SecretKeyFactorySpi#engineGetKeySpec(SecretKey,Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)
}
// port:end
