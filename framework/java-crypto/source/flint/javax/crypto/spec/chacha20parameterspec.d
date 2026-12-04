/*
 * Copyright (c) 2018, Oracle and/or its affiliates. All rights reserved.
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
// ChaCha20ParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.ChaCha20ParameterSpec`.
module flint.javax.crypto.spec.chacha20parameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.ChaCha20ParameterSpec sha256:5231632ad834ce098668aa109ff14efcc9dff4397eb6ed37d9eb8adad9f9e72f
/// This class specifies the parameters used with the <a href="https://tools.ietf.org/html/rfc7539">ChaCha20</a>
/// algorithm. The parameters consist of a 12-byte nonce and an initial counter value expressed as a 32-bit integer.
/// This class can be used to initialize a `Cipher` object that implements the ChaCha20 algorithm.
final class ChaCha20ParameterSpec : AlgorithmParameterSpec
{
    private enum int NONCE_LENGTH = 12;
    private byte[] nonce;
    private int counter;

    /// Constructs a parameter set for ChaCha20 from the given nonce and counter.
    this(byte[] nonce, int counter) pure
    {
        // port:translated javax.crypto.spec.ChaCha20ParameterSpec#<init>(byte[],int): B2 B3 B5 B7 B9 B11 B12 B18 B31
        this.counter = counter;
        this.nonce = nonce.dup;
        if ((cast(int) this.nonce.length) != NONCE_LENGTH)
        {
            throw new IllegalArgumentException("Nonce must be 12-bytes in length");
        }
    }

    /// Returns the nonce value.
    byte[] getNonce()
    {
        // port:body javax.crypto.spec.ChaCha20ParameterSpec#getNonce()
        return nonce.dup;
        // port:end-body
    }

    /// Returns the configured counter value.
    int getCounter() const pure nothrow @nogc
    {
        return this.counter;
    }
}
// port:end
