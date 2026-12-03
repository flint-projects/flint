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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// DESKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DESKeySpec`.
module flint.javax.crypto.spec.deskeyspec;

import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DESKeySpec sha256:c102a2d3d199e10adfb3cd943c18d8ba7baf17ac1b758693df39794c94e99de9
/// This class specifies a DES key.
class DESKeySpec : KeySpec
{
    /// The constant which defines the length of a DES key in bytes.
    enum int DES_KEY_LEN = 8;
    private byte[] key;

    /// Creates a DESKeySpec object using the first 8 bytes in key as the key material for the DES key. The bytes that
    /// constitute the DES key are those between key[0] and key[7] inclusive.
    this(byte[] key)
    {
        this(key, 0);
    }

    /// Creates a DESKeySpec object using the first 8 bytes in key, beginning at offset inclusive, as the key material
    /// for the DES key. The bytes that constitute the DES key are those between key[offset] and key[offset+7]
    /// inclusive.
    this(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#<init>(byte,int)
        assert(0, "port:body javax.crypto.spec.DESKeySpec#<init>(byte,int)");
        // port:end-body
    }

    /// Returns the DES key material.
    byte[] getKey()
    {
        // port:body javax.crypto.spec.DESKeySpec#getKey()
        assert(0, "port:body javax.crypto.spec.DESKeySpec#getKey()");
        // port:end-body
    }

    /// Checks if the given DES key material, starting at offset inclusive, is parity-adjusted.
    static bool isParityAdjusted(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#isParityAdjusted(byte,int)
        assert(0, "port:body javax.crypto.spec.DESKeySpec#isParityAdjusted(byte,int)");
        // port:end-body
    }

    /// Checks if the given DES key material is weak or semi-weak.
    static bool isWeak(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESKeySpec#isWeak(byte,int)
        assert(0, "port:body javax.crypto.spec.DESKeySpec#isWeak(byte,int)");
        // port:end-body
    }

    // port:pending javax.crypto.spec.DESKeySpec#WEAK_KEYS: a constant whose initializer is not a literal
}
// port:end
