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

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.SecretKeyFactorySpi sha256:7fecff3433d4a18ae78e526cfb68b6bb2b5bf6458d211ea5d3eebeea19a1470f
/// This class defines the Service Provider Interface (SPI) for the `SecretKeyFactory` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a secret-key factory for a particular algorithm. <P> A provider should document all the key specifications supported
/// by its secret key factory. For example, the DES secret-key factory supplied by the "SunJCE" provider supports
/// `DESKeySpec` as a transparent representation of DES keys, and that provider's secret-key factory for Triple DES keys
/// supports `DESedeKeySpec` as a transparent representation of Triple DES keys.
abstract class SecretKeyFactorySpi
{
    // port:pending javax.crypto.SecretKeyFactorySpi#engineGenerateSecret(KeySpec): type javax.crypto.SecretKey is not mapped to a D symbol

    // port:pending javax.crypto.SecretKeyFactorySpi#engineGetKeySpec(SecretKey,Class): type java.security.spec.KeySpec is not mapped to a D symbol

    // port:pending javax.crypto.SecretKeyFactorySpi#engineTranslateKey(SecretKey): type javax.crypto.SecretKey is not mapped to a D symbol
}
// port:end
