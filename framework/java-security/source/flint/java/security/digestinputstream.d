/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// DigestInputStream.java
// Modified by the Flint authors.

/// The Java type `java.security.DigestInputStream`.
module flint.java.security.digestinputstream;

import flint.java.security.messagedigest : MessageDigest;
import flint.java.io.filterinputstream : FilterInputStream;
import flint.java.io.inputstream : InputStream;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.DigestInputStream sha256:4ebd00268082cb19f9fd7fa234d53f9854124434d388ae94a82bd3b9118d8495
/// A transparent stream that updates the associated message digest using the bits going through the stream. To complete
/// the message digest computation, call one of the `digest` methods on the associated message digest after your calls
/// to one of this digest input stream's `read` methods. It is possible to turn this stream on or off (see `on`). When
/// it is on, a call to one of the `read` methods results in an update on the message digest. But when it is off, the
/// message digest is not updated. The default is for the stream to be on. Note that digest objects can compute only one
/// digest (see `MessageDigest`), so that in order to compute intermediate digests, a caller should retain a handle onto
/// the digest object, and clone it for each digest to be computed, leaving the original digest untouched.
class DigestInputStream : FilterInputStream
{
    private bool on_ = true;
    /// The message digest associated with this stream.
    protected MessageDigest digest;

    /// Creates a digest input stream, using the specified input stream and message digest.
    this(InputStream stream, MessageDigest digest)
    {
        // port:translated java.security.DigestInputStream#<init>(InputStream,MessageDigest): B3 B12 B23
        super(stream);
        setMessageDigest(digest);
    }

    /// Returns the message digest associated with this stream.
    MessageDigest getMessageDigest() pure nothrow @nogc
    {
        return this.digest;
    }

    /// Associates the specified message digest with this stream.
    void setMessageDigest(MessageDigest digest)
    {
        this.digest = digest;
    }

    /// Reads a byte, and updates the message digest (if the digest function is on). That is, this method reads a byte
    /// from the input stream, blocking until the byte is actually read. If the digest function is on (see `on`), this
    /// method will then call `update` on the message digest associated with this stream, passing it the byte read.
    override int read()
    {
        // port:body java.security.DigestInputStream#read()
        assert(0, "port:body java.security.DigestInputStream#read()");
        // port:end-body
    }

    /// Reads into a byte array, and updates the message digest (if the digest function is on). That is, this method
    /// reads up to `len` bytes from the input stream into the array `b`, starting at offset `off`. This method blocks
    /// until the data is actually read. If the digest function is on (see `on`), this method will then call `update` on
    /// the message digest associated with this stream, passing it the data.
    override int read(scope ubyte[] b, int off, int len)
    {
        // port:body java.security.DigestInputStream#read(byte[],int,int)
        assert(0, "port:body java.security.DigestInputStream#read(byte[],int,int)");
        // port:end-body
    }

    /// Turns the digest function on or off. The default is on. When it is on, a call to one of the `read` methods
    /// results in an update on the message digest. But when it is off, the message digest is not updated.
    void on(bool on)
    {
        this.on_ = on;
    }

    /// Prints a string representation of this digest input stream and its associated message digest object.
    override string toString()
    {
        // port:body java.security.DigestInputStream#toString()
        assert(0, "port:body java.security.DigestInputStream#toString()");
        // port:end-body
    }
}
// port:end
