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
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.key : Key;
import flint.engine.aot.any : Any;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.MacSpi sha256:d59bb361c5ab2c652a475bf2ff4fa89dbb5ac996573ca2fd5429c6dafb426afb
/// This class defines the Service Provider Interface (SPI) for the `Mac` class. All the abstract methods in this class
/// must be implemented by each cryptographic service provider who wishes to supply the implementation of a particular
/// MAC algorithm. Implementations are free to implement the Cloneable interface.
abstract class MacSpi
{
    /// Returns the length of the MAC in bytes.
    protected abstract int engineGetMacLength();

    /// Initializes the MAC with the given (secret) key and algorithm parameters.
    protected abstract void engineInit(Key key, AlgorithmParameterSpec params);

    /// Processes the given byte.
    protected abstract void engineUpdate(byte input);

    /// Processes the first `len` bytes in `input`, starting at `offset` inclusive.
    protected abstract void engineUpdate(byte[] input, int offset, int len);

    /// Processes `input.remaining()` bytes in the ByteBuffer `input`, starting at `input.position()`. Upon return, the
    /// buffer's position will be equal to its limit; its limit will not have changed. Subclasses should consider
    /// overriding this method if they can process ByteBuffers more efficiently than byte arrays.
    protected void engineUpdate(ByteBuffer input)
    {
        // port:body javax.crypto.MacSpi#engineUpdate(ByteBuffer)
        import flint.javax.crypto.cipherspi : CipherSpi;
        import flint.java.internal.nullcheck : throwNullPointerException;

        if (input is null) // R8: Java dereferences it first, so it throws NullPointerException
            throwNullPointerException();
        if (!input.hasRemaining())
            return;
        if (input.hasArray())
        {
            auto b = input.array();
            const ofs = input.arrayOffset();
            const pos = input.position();
            const lim = input.limit();
            engineUpdate(b, ofs + pos, lim - pos);
            input.position(lim);
        }
        else
        {
            int len = input.remaining();
            auto b = new byte[CipherSpi.getTempArraySize(len)];
            while (len > 0)
            {
                const chunk = len < cast(int) b.length ? len : cast(int) b.length;
                input.get(b, 0, chunk);
                engineUpdate(b, 0, chunk);
                len -= chunk;
            }
        }
        // port:end-body
    }

    /// Completes the MAC computation and resets the MAC for further use, maintaining the secret key that the MAC was
    /// initialized with.
    protected abstract byte[] engineDoFinal();

    /// Resets the MAC for further use, maintaining the secret key that the MAC was initialized with.
    protected abstract void engineReset();

    /// Returns a clone if the implementation is cloneable.
    Any clone()
    {
        // port:body javax.crypto.MacSpi#clone()
        import flint.java.lang.clonenotsupportedexception : CloneNotSupportedException;

        // Cloneable is not a D base (P2): a MacSpi isn't Cloneable unless it overrides clone (the engine's HMAC copies
        // its OpenSSL context through Mac.clone), so Java's else branch applies.
        throw new CloneNotSupportedException();
        // port:end-body
    }
}

@("port:oracle javax.crypto.MacSpi#engineUpdate(ByteBuffer)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    {
        auto thrown = collectException((cast(MacSpi) new BlackHole!(MacSpi)()).engineUpdate(cast(ByteBuffer) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
