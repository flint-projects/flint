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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// CipherOutputStream.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.CipherOutputStream`.
module flint.javax.crypto.cipheroutputstream;

import flint.javax.crypto.cipher : Cipher;
import flint.java.io.filteroutputstream : FilterOutputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.internal.arrays : checkSize;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.CipherOutputStream sha256:be1ca9c4b88c8ef292e683325fa7769870516ebea394dbdc2d76dad014ff584a
/// A `CipherOutputStream` is composed of an `OutputStream` and a `Cipher` object so that write() methods first process
/// the data before writing them out to the underlying `OutputStream`. The `Cipher` object must be fully initialized
/// before being used by a `CipherOutputStream`. For example, if the `Cipher` object is initialized for encryption, the
/// `CipherOutputStream` will attempt to encrypt data before writing out the encrypted data. This class adheres strictly
/// to the semantics, especially the failure semantics, of its ancestor classes `java.io.OutputStream` and
/// `java.io.FilterOutputStream`. This class has exactly those methods specified in its ancestor classes, and overrides
/// them all. Moreover, this class catches all exceptions that are not thrown by its ancestor classes. In particular,
/// this class catches `BadPaddingException` and other exceptions thrown by failed integrity checks during decryption.
/// These exceptions are not re-thrown, so the client will not be informed that integrity checks failed. Because of this
/// behavior, this class may not be suitable for use with decryption in an authenticated mode of operation (e.g. GCM) if
/// the application requires explicit notification when authentication fails. Such an application can use the `Cipher`
/// API directly as an alternative to using this class. It is crucial for a programmer using this class not to use
/// methods that are not defined or overridden in this class (such as a new method or constructor that is later added to
/// one of the super classes), because the design and implementation of those methods are unlikely to have considered
/// security impact with regard to `CipherOutputStream`.
class CipherOutputStream : FilterOutputStream
{
    private Cipher cipher;
    private OutputStream output;
    private byte[] ibuffer;
    private byte[] obuffer = null;
    private bool closed = false;

    /// Ensure obuffer is big enough for the next update or doFinal operation, given the input length `inLen` (in bytes)
    /// If obuffer is null/zero-sized, do not allocate a new buffer. This reduces allocation for authenticated
    /// decryption that never returns data from update
    private void ensureCapacity(int inLen)
    {
        // port:translated javax.crypto.CipherOutputStream#ensureCapacity(int): B1 B2 B3 B5 B7 B8 B9 B12 B22 B31 B32
        if ((obuffer is null) || ((cast(int) obuffer.length) == 0))
        {
            return;
        }
        if (cipher is null)
            throwNullPointerException();
        int minLen = cipher.getOutputSize(inLen);
        if ((cast(int) obuffer.length) < minLen)
        {
            obuffer = new byte[](checkSize(minLen));
        }
    }

    /// Constructs a `CipherOutputStream` from an `OutputStream` and a `Cipher` object. Note: if the specified output
    /// stream or cipher is `null`, `a NullPointerException` may be thrown later when they are used.
    this(OutputStream os, Cipher c)
    {
        // port:body javax.crypto.CipherOutputStream#<init>(OutputStream,Cipher)
        assert(0, "port:body javax.crypto.CipherOutputStream#<init>(OutputStream,Cipher)");
        // port:end-body
    }

    /// Constructs a `CipherOutputStream` from an `OutputStream` without specifying a `Cipher` object. This has the
    /// effect of constructing a `CipherOutputStream` using a `NullCipher`. Note: if the specified output stream is
    /// `null`, a `NullPointerException` may be thrown later when it is used.
    protected this(OutputStream os)
    {
        // port:body javax.crypto.CipherOutputStream#<init>(OutputStream)
        assert(0, "port:body javax.crypto.CipherOutputStream#<init>(OutputStream)");
        // port:end-body
    }

    /// Writes the specified byte to this output stream.
    override void write(int b)
    {
        // port:body javax.crypto.CipherOutputStream#write(int)
        assert(0, "port:body javax.crypto.CipherOutputStream#write(int)");
        // port:end-body
    }

    /// Writes `b.length` bytes from the specified byte array to this output stream. The `write` method of
    /// `CipherOutputStream` calls the `write` method of three arguments with the three arguments `b`, `0`, and
    /// `b.length`.
    override void write(scope const(ubyte)[] b)
    {
        // port:body javax.crypto.CipherOutputStream#write(byte[])
        assert(0, "port:body javax.crypto.CipherOutputStream#write(byte[])");
        // port:end-body
    }

    /// Writes `len` bytes from the specified byte array starting at offset `off` to this output stream.
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        // port:body javax.crypto.CipherOutputStream#write(byte[],int,int)
        assert(0, "port:body javax.crypto.CipherOutputStream#write(byte[],int,int)");
        // port:end-body
    }

    /// Flushes this output stream by forcing any buffered output bytes that have already been processed by the
    /// encapsulated `Cipher` object to be written out. Any bytes buffered by the encapsulated `Cipher` object and
    /// waiting to be processed by it will not be written out. For example, if the encapsulated `Cipher` object is a
    /// block cipher, and the total number of bytes written using one of the `write` methods is less than the cipher's
    /// block size, no bytes will be written out.
    override void flush()
    {
        // port:translated javax.crypto.CipherOutputStream#flush(): B3 B12 B22
        if (output is null)
            throwNullPointerException();
        output.flush();
    }

    /// Closes this output stream and releases any system resources associated with this stream. This method invokes the
    /// `doFinal` method of the encapsulated `Cipher` object, which causes any bytes buffered by the encapsulated
    /// `Cipher` object to be processed. The result is written out by calling the `flush` method of this output stream.
    /// This method resets the encapsulated `Cipher` object to its initial state and calls the `close` method of the
    /// underlying output stream.
    override void close()
    {
        // port:body javax.crypto.CipherOutputStream#close()
        assert(0, "port:body javax.crypto.CipherOutputStream#close()");
        // port:end-body
    }
}
// port:end
