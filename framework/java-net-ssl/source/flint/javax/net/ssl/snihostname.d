/*
 * Copyright (c) 2012, 2023, Oracle and/or its affiliates. All rights reserved.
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
// SNIHostName.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SNIHostName`.
module flint.javax.net.ssl.snihostname;

import flint.javax.net.ssl.snimatcher : SNIMatcher;
import flint.javax.net.ssl.sniservername : SNIServerName;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SNIHostName sha256:dcbe48395c723b7d4763e339e1dd8e2ef195062c83f4c6028bfaf5857a627c5a
/// Instances of this class represent a server name of type `host_name` in a Server Name Indication (SNI) extension. <P>
/// As described in section 3, "Server Name Indication", of <A HREF="http://www.ietf.org/rfc/rfc6066.txt">TLS Extensions
/// (RFC 6066)</A>, "HostName" contains the fully qualified DNS hostname of the server, as understood by the client. The
/// encoded server name value of a hostname is represented as a byte string using ASCII encoding without a trailing dot.
/// This allows the support of Internationalized Domain Names (IDN) through the use of A-labels (the ASCII-Compatible
/// Encoding (ACE) form of a valid string of Internationalized Domain Names for Applications (IDNA)) defined in <A
/// HREF="http://www.ietf.org/rfc/rfc5890.txt">RFC 5890</A>. <P> Note that `SNIHostName` objects are immutable.
final class SNIHostName : SNIServerName
{
    private string hostname;

    @disable this();

    /// Returns the `StandardCharsets.US_ASCII`-compliant hostname of this `SNIHostName` object. <P> Note that, per <A
    /// HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC 6066</A>, the returned hostname may be an internationalized
    /// domain name that contains A-labels. See <A HREF="http://www.ietf.org/rfc/rfc5890.txt">RFC 5890</A> for more
    /// information about the detailed A-label specification.
    string getAsciiName() const pure nothrow @nogc
    {
        return this.hostname;
    }

    /// Returns a string representation of the object, including the DNS hostname in this `SNIHostName` object. <P> The
    /// exact details of the representation are unspecified and subject to change, but the following may be regarded as
    /// typical: "type=host_name (0), value=`<hostname>`" The "`<hostname>`" is an ASCII representation of the hostname,
    /// which may contain A-labels. For example, a returned value of a pseudo hostname may look like: "type=host_name
    /// (0), value=www.example.com" or "type=host_name (0), value=xn--fsqu00a.xn--0zwm56d" <P> Please NOTE that the
    /// exact details of the representation are unspecified and subject to change.
    override string toString() pure nothrow
    {
        // port:translated javax.net.ssl.SNIHostName#toString(): B1 B2 B3 B19
        return "type=host_name (0), value=" ~ hostname;
    }

    // port:pending javax.net.ssl.SNIHostName#<init>(String): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName#<init>(byte[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName#checkHostName(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName#createSNIMatcher(String): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName#equals(Object): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName#hashCode(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SNIHostName.SNIHostNameMatcher: a nested class (R13)
}
// port:end
