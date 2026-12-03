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

import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SNIServerName sha256:c602cc9f2f99fad6baa89aeca3107525864819e910ed71059d02189e0002962d
/// Instances of this class represent a server name in a Server Name Indication (SNI) extension. <P> The SNI extension
/// is a feature that extends the SSL/TLS/DTLS protocols to indicate what server name the client is attempting to
/// connect to during handshaking. See section 3, "Server Name Indication", of <A
/// HREF="http://www.ietf.org/rfc/rfc6066.txt">TLS Extensions (RFC 6066)</A>. <P> `SNIServerName` objects are immutable.
/// Subclasses should not provide methods that can change the state of an instance once it has been created.
abstract class SNIServerName
{
    mixin JavaObject;

    private int type;
    private byte[] encoded;

    /// Creates an `SNIServerName` using the specified name type and encoded value. <P> Note that the `encoded` byte
    /// array is cloned to protect against subsequent modification.
    protected this(int type, byte[] encoded) pure
    {
        // port:translated javax.net.ssl.SNIServerName#<init>(int,byte[]): B2 B3 B5 B7 B9 B11 B12 B18 B31
        if (type < 0)
        {
            throw new IllegalArgumentException("Server name type cannot be less than zero");
        }
        else if (type > 255)
        {
            throw new IllegalArgumentException("Server name type cannot be greater than 255");
        }
        this.type = type;
        this.encoded = encoded.dup;
    }

    /// Returns the name type of this server name.
    final int getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns a copy of the encoded server name value of this server name.
    final byte[] getEncoded() pure nothrow
    {
        // port:translated javax.net.ssl.SNIServerName#getEncoded(): B1 B3 B12 B31
        return encoded.dup;
    }

    /// Indicates whether some other object is "equal to" this server name.
    bool equals(Object other)
    {
        // port:body javax.net.ssl.SNIServerName#equals(Object)
        assert(0, "port:body javax.net.ssl.SNIServerName#equals(Object)");
        // port:end-body
    }

    /// Returns a hash code value for this server name. <P> The hash code value is generated using the name type and
    /// encoded value of this server name.
    int hashCode()
    {
        // port:body javax.net.ssl.SNIServerName#hashCode()
        assert(0, "port:body javax.net.ssl.SNIServerName#hashCode()");
        // port:end-body
    }

    /// Returns a string representation of this server name, including the server name type and the encoded server name
    /// value in this `SNIServerName` object. <P> The exact details of the representation are unspecified and subject to
    /// change, but the following may be regarded as typical: "type=`<name type>`, value=`<name value>`" <P> In this
    /// class, the format of "`<name type>`" is "[LITERAL] (INTEGER)", where the optional "LITERAL" is the literal name,
    /// and INTEGER is the integer value of the name type. The format of "`<name value>`" is "XX:...:XX", where "XX" is
    /// the hexadecimal digit representation of a byte value. For example, a returned value of a pseudo server name may
    /// look like: "type=(31), value=77:77:77:2E:65:78:61:6D:70:6C:65:2E:63:6E" or "type=host_name (0),
    /// value=77:77:77:2E:65:78:61:6D:70:6C:65:2E:63:6E" <P> Please NOTE that the exact details of the representation
    /// are unspecified and subject to change, and subclasses may override the method with their own formats.
    override string toString()
    {
        // port:body javax.net.ssl.SNIServerName#toString()
        assert(0, "port:body javax.net.ssl.SNIServerName#toString()");
        // port:end-body
    }

    private static string toHexString(byte[] bytes)
    {
        // port:body javax.net.ssl.SNIServerName#toHexString(byte[])
        assert(0, "port:body javax.net.ssl.SNIServerName#toHexString(byte[])");
        // port:end-body
    }
}
// port:end
