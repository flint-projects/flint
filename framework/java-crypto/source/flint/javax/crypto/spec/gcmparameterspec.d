/*
 * Copyright (c) 2011, 2018, Oracle and/or its affiliates. All rights reserved.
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
// GCMParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.GCMParameterSpec`.
module flint.javax.crypto.spec.gcmparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.internal.arrays : checkSize;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.GCMParameterSpec sha256:56720a99c6cbf25dbe95cd6b8ef600fd7c41f81d48bcb2bf28b317f920c24d2f
/// Specifies the set of parameters required by a `javax.crypto.Cipher` using the Galois/Counter Mode (GCM) mode. Simple
/// block cipher modes (such as CBC) generally require only an initialization vector (such as `IvParameterSpec`), but
/// GCM needs these parameters: `IV`: Initialization Vector (IV) `tLen`: length (in bits) of authentication tag T In
/// addition to the parameters described here, other GCM inputs/output (Additional Authenticated Data (AAD), Keys, block
/// ciphers, plain/ciphertext and authentication tags) are handled in the `Cipher` class. Please see <a
/// href="http://www.ietf.org/rfc/rfc5116.txt"> RFC 5116 </a> for more information on the Authenticated Encryption with
/// Associated Data (AEAD) algorithm, and <a href= "http://csrc.nist.gov/publications/nistpubs/800-38D/SP-800-38D.pdf">
/// NIST Special Publication 800-38D</a>, "NIST Recommendation for Block Cipher Modes of Operation: Galois/Counter Mode
/// (GCM) and GMAC." The GCM specification states that `tLen` may only have the values {128, 120, 112, 104, 96}, or {64,
/// 32} for certain applications. Other values can be specified for this class, but not all CSP implementations will
/// support them.
class GCMParameterSpec : AlgorithmParameterSpec
{
    private byte[] iv;
    private int tLen;

    /// Constructs a GCMParameterSpec using the specified authentication tag bit-length and IV buffer.
    this(int tLen, byte[] src)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#<init>(int,byte[])
        if (src is null)
            throw new IllegalArgumentException("src array is null");
        init(tLen, src, 0, cast(int) src.length);
        // port:end-body
    }

    /// Constructs a GCMParameterSpec object using the specified authentication tag bit-length and a subset of the
    /// specified buffer as the IV.
    this(int tLen, byte[] src, int offset, int len)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#<init>(int,byte[],int,int)
        init(tLen, src, offset, len);
        // port:end-body
    }

    private void init(int tLen, byte[] src, int offset, int len)
    {
        // port:body javax.crypto.spec.GCMParameterSpec#init(int,byte[],int,int)
        if (tLen < 0)
            throw new IllegalArgumentException("Length argument is negative");
        this.tLen = tLen;
        if (src is null || len < 0 || offset < 0 || len > cast(long) src.length - offset)
            throw new IllegalArgumentException("Invalid buffer arguments");
        iv = src[offset .. offset + len].dup;
        // port:end-body
    }

    /// Returns the authentication tag length.
    int getTLen() const pure nothrow @nogc
    {
        return this.tLen;
    }

    /// Returns the Initialization Vector (IV).
    byte[] getIV()
    {
        // port:body javax.crypto.spec.GCMParameterSpec#getIV()
        return iv.dup;
        // port:end-body
    }
}
// port:end
