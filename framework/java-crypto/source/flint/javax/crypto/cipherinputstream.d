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
// CipherInputStream.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.CipherInputStream`.
module flint.javax.crypto.cipherinputstream;

import flint.javax.crypto.cipher : Cipher;
import flint.java.io.filterinputstream : FilterInputStream;
import flint.java.io.inputstream : InputStream;
import flint.java.internal.arrays : checkSize;
import flint.java.internal.nullcheck : throwNullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.CipherInputStream sha256:ca664aa62555151e9830815282529a1353606d2278e16671a92c0d03022febb7
/// A `CipherInputStream` is composed of an `InputStream` and a `Cipher` object so that read() methods return data that
/// are read in from the underlying `InputStream` but have been additionally processed by the `Cipher` object. The
/// `Cipher` object must be fully initialized before being used by a `CipherInputStream`. For example, if the `Cipher`
/// object is initialized for decryption, the `CipherInputStream` will attempt to read in data and decrypt them, before
/// returning the decrypted data. This class adheres strictly to the semantics, especially the failure semantics, of its
/// ancestor classes `java.io.FilterInputStream` and `java.io.InputStream`. This class has exactly those methods
/// specified in its ancestor classes, and overrides them all. Moreover, this class catches all exceptions that are not
/// thrown by its ancestor classes. In particular, the `skip` method skips, and the `available` method counts only data
/// that have been processed by the encapsulated `Cipher` object. This class may catch `BadPaddingException` and other
/// exceptions thrown by failed integrity checks during decryption. These exceptions are not re-thrown, so the client
/// may not be informed that integrity checks failed. Because of this behavior, this class may not be suitable for use
/// with decryption in an authenticated mode of operation (e.g. GCM). Applications that require authenticated encryption
/// can use the `Cipher` API directly as an alternative to using this class. It is crucial for a programmer using this
/// class not to use methods that are not defined or overridden in this class (such as a new method or constructor that
/// is later added to one of the super classes), because the design and implementation of those methods are unlikely to
/// have considered security impact with regard to `CipherInputStream`.
class CipherInputStream : FilterInputStream
{
    private Cipher cipher;
    private InputStream input;
    private byte[] ibuffer;
    private bool done = false;
    private byte[] obuffer = null;
    private int ostart = 0;
    private int ofinish = 0;
    private bool closed = false;

    /// Ensure obuffer is big enough for the next update or doFinal operation, given the input length `inLen` (in bytes)
    /// The ostart and ofinish indices are reset to 0. If obuffer is null/zero-sized, do not allocate a new buffer. This
    /// reduces allocation for authenticated decryption that never returns data from update
    private void ensureCapacity(int inLen)
    {
        // port:translated javax.crypto.CipherInputStream#ensureCapacity(int): B1 B2 B3 B5 B7 B8 B9 B12 B22 B31 B32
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
        ostart = 0;
        ofinish = 0;
    }

    /// Private convenience function, read in data from the underlying input stream and process them with cipher. This
    /// method is called when the processed bytes inside obuffer has been exhausted. Entry condition: ostart = ofinish
    /// Exit condition: ostart = 0 AND ostart <= ofinish return (ofinish-ostart) (we have this many bytes for you)
    /// return 0 (no data now, but could have more later) return -1 (absolutely no more data) Note: Exceptions are only
    /// thrown after the stream is completely read. For AEAD ciphers a read() of any length will internally cause the
    /// whole stream to be read fully and verify the authentication tag before returning decrypted data or exceptions.
    private int getMoreData()
    {
        // port:body javax.crypto.CipherInputStream#getMoreData()
        assert(0, "port:body javax.crypto.CipherInputStream#getMoreData()");
        // port:end-body
    }

    /// Constructs a `CipherInputStream` from an `InputStream` and a `Cipher` object. Note: if the specified input
    /// stream or cipher is `null`, a `NullPointerException` may be thrown later when they are used.
    this(InputStream is_, Cipher c)
    {
        // port:body javax.crypto.CipherInputStream#<init>(InputStream,Cipher)
        assert(0, "port:body javax.crypto.CipherInputStream#<init>(InputStream,Cipher)");
        // port:end-body
    }

    /// Constructs a `CipherInputStream` from an `InputStream` without specifying a `Cipher` object. This has the effect
    /// of constructing a `CipherInputStream` using a `NullCipher`. Note: if the specified input stream is `null`, a
    /// `NullPointerException` may be thrown later when it is used.
    protected this(InputStream is_)
    {
        // port:body javax.crypto.CipherInputStream#<init>(InputStream)
        assert(0, "port:body javax.crypto.CipherInputStream#<init>(InputStream)");
        // port:end-body
    }

    /// Reads the next byte of data from this input stream. The value byte is returned as an `int` in the range `0` to
    /// `255`. If no byte is available because the end of the stream has been reached, the value `-1` is returned. This
    /// method blocks until input data is available, the end of the stream is detected, or an exception is thrown.
    override int read()
    {
        // port:body javax.crypto.CipherInputStream#read()
        assert(0, "port:body javax.crypto.CipherInputStream#read()");
        // port:end-body
    }

    /// Reads up to `b.length` bytes of data from this input stream into an array of bytes. The `read` method of
    /// `InputStream` calls the `read` method of three arguments with the arguments `b`, `0`, and `b.length`.
    override int read(scope ubyte[] b)
    {
        // port:body javax.crypto.CipherInputStream#read(byte[])
        assert(0, "port:body javax.crypto.CipherInputStream#read(byte[])");
        // port:end-body
    }

    /// Reads up to `len` bytes of data from this input stream into an array of bytes. This method blocks until some
    /// input is available. If the first argument is `null`, up to `len` bytes are read and discarded.
    override int read(scope ubyte[] b, int off, int len)
    {
        // port:body javax.crypto.CipherInputStream#read(byte[],int,int)
        assert(0, "port:body javax.crypto.CipherInputStream#read(byte[],int,int)");
        // port:end-body
    }

    /// Skips `n` bytes of input from the bytes that can be read from this input stream without blocking. Fewer bytes
    /// than requested might be skipped. The actual number of bytes skipped is equal to `n` or the result of a call to
    /// `available`, whichever is smaller. If `n` is less than zero, no bytes are skipped. The actual number of bytes
    /// skipped is returned.
    override long skip(long n)
    {
        // port:translated javax.crypto.CipherInputStream#skip(long): B1 B2 B3 B4 B5 B7 B8 B9 B14
        int available = ofinish - ostart;
        if (n > available)
        {
            n = available;
        }
        if (n < 0)
        {
            return 0;
        }
        ostart += (cast(int) n);
        return n;
    }

    /// Returns the number of bytes that can be read from this input stream without blocking. The `available` method of
    /// `InputStream` returns `0`. This method <B>should</B> be overridden by subclasses.
    override int available()
    {
        // port:translated javax.crypto.CipherInputStream#available(): B1 B3 B4
        return (ofinish - ostart);
    }

    /// Closes this input stream and releases any system resources associated with the stream. The `close` method of
    /// `CipherInputStream` calls the `close` method of its underlying input stream.
    override void close()
    {
        // port:body javax.crypto.CipherInputStream#close()
        assert(0, "port:body javax.crypto.CipherInputStream#close()");
        // port:end-body
    }

    /// Tests if this input stream supports the `mark` and `reset` methods, which it does not.
    override bool markSupported()
    {
        // port:translated javax.crypto.CipherInputStream#markSupported(): B1 B2
        return false;
    }
}
// port:end
