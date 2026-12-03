/*
 * Copyright (c) 1997, 2013, Oracle and/or its affiliates. All rights reserved.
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
// KeySpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.KeySpec`.
module flint.java.security.spec.keyspec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.KeySpec sha256:42d59328d5a65f068a0cca3a2bde1e8a00d2cf7d4ad5f4daa0192736992e1ab9
/// A (transparent) specification of the key material that constitutes a cryptographic key. If the key is stored on a
/// hardware device, its specification may contain information that helps identify the key on the device. <P> A key may
/// be specified in an algorithm-specific way, or in an algorithm-independent encoding format (such as ASN.1). For
/// example, a DSA private key may be specified by its components `x`, `p`, `q`, and `g` (see `DSAPrivateKeySpec`), or
/// it may be specified using its DER encoding (see `PKCS8EncodedKeySpec`). <P> This interface contains no methods or
/// constants. Its only purpose is to group (and provide type safety for) all key specifications. All key specifications
/// must implement this interface.
interface KeySpec
{
}
// port:end
