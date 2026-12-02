/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// MacSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.MacSpi`.
module flint.javax.crypto.macspi;

import flint.java.nio.bytebuffer : ByteBuffer;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.MacSpi sha256:e6677006db58b2d9836d0bcd0127774ff8defe00e8aa41bce15288c7b1f520b9
/// This class defines the Service Provider Interface (SPI) for the `Mac` class. All the abstract methods in this class
/// must be implemented by each cryptographic service provider who wishes to supply the implementation of a particular
/// MAC algorithm. Implementations are free to implement the Cloneable interface.
abstract class MacSpi
{
    /// Returns the length of the MAC in bytes.
    protected abstract int engineGetMacLength();

    /// Processes the given byte.
    protected abstract void engineUpdate(byte input);

    /// Processes the first `len` bytes in `input`, starting at `offset` inclusive.
    protected abstract void engineUpdate(byte[] input, int offset, int len);

    /// Completes the MAC computation and resets the MAC for further use, maintaining the secret key that the MAC was
    /// initialized with.
    protected abstract byte[] engineDoFinal();

    /// Resets the MAC for further use, maintaining the secret key that the MAC was initialized with.
    protected abstract void engineReset();

    // port:pending javax.crypto.MacSpi#clone(): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.MacSpi#engineInit(Key,AlgorithmParameterSpec): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.MacSpi#engineUpdate(ByteBuffer): the body is not written yet (--strip-pending)
}
// port:end
