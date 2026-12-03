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
// DESedeKeySpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.DESedeKeySpec`.
module flint.javax.crypto.spec.desedekeyspec;

import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.spec.keyspec : KeySpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.DESedeKeySpec sha256:d6d60afc53a8691687019993e59081583bccf7c8b3083e394866799a510c51c8
/// This class specifies a DES-EDE ("triple-DES") key.
class DESedeKeySpec : KeySpec
{
    /// The constant which defines the length of a DESede key in bytes.
    enum int DES_EDE_KEY_LEN = 24;
    private byte[] key;

    /// Creates a DESedeKeySpec object using the first 24 bytes in key as the key material for the DES-EDE key. The
    /// bytes that constitute the DES-EDE key are those between key[0] and key[23] inclusive
    this(byte[] key)
    {
        this(key, 0);
    }

    /// Creates a DESedeKeySpec object using the first 24 bytes in key, beginning at offset inclusive, as the key
    /// material for the DES-EDE key. The bytes that constitute the DES-EDE key are those between key[offset] and
    /// key[offset+23] inclusive.
    this(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESedeKeySpec#<init>(byte,int)
        assert(0, "port:body javax.crypto.spec.DESedeKeySpec#<init>(byte,int)");
        // port:end-body
    }

    /// Returns the DES-EDE key.
    byte[] getKey()
    {
        // port:body javax.crypto.spec.DESedeKeySpec#getKey()
        assert(0, "port:body javax.crypto.spec.DESedeKeySpec#getKey()");
        // port:end-body
    }

    /// Checks if the given DES-EDE key, starting at offset inclusive, is parity-adjusted.
    static bool isParityAdjusted(byte[] key, int offset)
    {
        // port:body javax.crypto.spec.DESedeKeySpec#isParityAdjusted(byte,int)
        assert(0, "port:body javax.crypto.spec.DESedeKeySpec#isParityAdjusted(byte,int)");
        // port:end-body
    }
}
// port:end
