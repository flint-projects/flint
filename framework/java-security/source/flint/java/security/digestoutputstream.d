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
// DigestOutputStream.java
// Modified by the Flint authors.

/// The Java type `java.security.DigestOutputStream`.
module flint.java.security.digestoutputstream;

import flint.java.security.messagedigest : MessageDigest;
import flint.java.io.filteroutputstream : FilterOutputStream;
import flint.java.io.outputstream : OutputStream;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.DigestOutputStream sha256:9650d4e7763b3cf770561e0e57bf66616e77e20a4c9563c5ffa2f0e4873949a8
/// A transparent stream that updates the associated message digest using the bits going through the stream. To complete
/// the message digest computation, call one of the `digest` methods on the associated message digest after your calls
/// to one of this digest output stream's `write` methods. It is possible to turn this stream on or off (see `on`). When
/// it is on, a call to one of the `write` methods results in an update on the message digest. But when it is off, the
/// message digest is not updated. The default is for the stream to be on.
class DigestOutputStream : FilterOutputStream
{
    private bool on_ = true;
    /// The message digest associated with this stream.
    protected MessageDigest digest;

    /// Creates a digest output stream, using the specified output stream and message digest.
    this(OutputStream stream, MessageDigest digest)
    {
        // port:translated java.security.DigestOutputStream#<init>(OutputStream,MessageDigest): B3 B12 B23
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

    /// Updates the message digest (if the digest function is on) using the specified byte, and in any case writes the
    /// byte to the output stream. That is, if the digest function is on (see `on`), this method calls `update` on the
    /// message digest associated with this stream, passing it the byte `b`. This method then writes the byte to the
    /// output stream, blocking until the byte is actually written.
    override void write(int b)
    {
        // port:body java.security.DigestOutputStream#write(int)
        assert(0, "port:body java.security.DigestOutputStream#write(int)");
        // port:end-body
    }

    /// Updates the message digest (if the digest function is on) using the specified subarray, and in any case writes
    /// the subarray to the output stream. That is, if the digest function is on (see `on`), this method calls `update`
    /// on the message digest associated with this stream, passing it the subarray specifications. This method then
    /// writes the subarray bytes to the output stream, blocking until the bytes are actually written.
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        // port:body java.security.DigestOutputStream#write(byte[],int,int)
        assert(0, "port:body java.security.DigestOutputStream#write(byte[],int,int)");
        // port:end-body
    }

    /// Turns the digest function on or off. The default is on. When it is on, a call to one of the `write` methods
    /// results in an update on the message digest. But when it is off, the message digest is not updated.
    void on(bool on)
    {
        this.on_ = on;
    }

    /// Prints a string representation of this digest output stream and its associated message digest object.
    override string toString()
    {
        // port:body java.security.DigestOutputStream#toString()
        assert(0, "port:body java.security.DigestOutputStream#toString()");
        // port:end-body
    }
}
// port:end
