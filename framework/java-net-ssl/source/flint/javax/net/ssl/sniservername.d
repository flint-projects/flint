/*
 * Copyright (c) 2012, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/net/ssl/
// SNIServerName.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SNIServerName`.
module flint.javax.net.ssl.sniservername;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SNIServerName sha256:dbf48fcf0dcfc14cd06897e99cee486d31e4f3e6595ccdd43d7e0a40d38c9a76
/// Instances of this class represent a server name in a Server Name Indication (SNI) extension. <P> The SNI extension
/// is a feature that extends the SSL/TLS/DTLS protocols to indicate what server name the client is attempting to
/// connect to during handshaking. See section 3, "Server Name Indication", of <A
/// HREF="http://www.ietf.org/rfc/rfc6066.txt">TLS Extensions (RFC 6066)</A>. <P> `SNIServerName` objects are immutable.
/// Subclasses should not provide methods that can change the state of an instance once it has been created.
abstract class SNIServerName
{
    private int type;
    private byte[] encoded;

    @disable this();

    /// Returns the name type of this server name.
    final int getType() const pure nothrow @nogc
    {
        return this.type;
    }

    // port:pending javax.net.ssl.SNIServerName#<init>(int,byte[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIServerName#equals(Object): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIServerName#getEncoded(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIServerName#hashCode(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIServerName#toHexString(byte[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIServerName#toString(): the body is not written yet (--strip-pending)
}
// port:end
