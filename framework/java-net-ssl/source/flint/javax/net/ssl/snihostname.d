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

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SNIHostName sha256:3a39d5c7e3319291db43a4a5c1aa0e10dc777780e5e023a048fd35c1094dbf3e
/// Instances of this class represent a server name of type `host_name` in a Server Name Indication (SNI) extension. <P>
/// As described in section 3, "Server Name Indication", of <A HREF="http://www.ietf.org/rfc/rfc6066.txt">TLS Extensions
/// (RFC 6066)</A>, "HostName" contains the fully qualified DNS hostname of the server, as understood by the client. The
/// encoded server name value of a hostname is represented as a byte string using ASCII encoding without a trailing dot.
/// This allows the support of Internationalized Domain Names (IDN) through the use of A-labels (the ASCII-Compatible
/// Encoding (ACE) form of a valid string of Internationalized Domain Names for Applications (IDNA)) defined in <A
/// HREF="http://www.ietf.org/rfc/rfc5890.txt">RFC 5890</A>. <P> Note that `SNIHostName` objects are immutable.
final class SNIHostName : SNIServerName
{
    mixin JavaObject;

    private string hostname;

    /// Creates an `SNIHostName` using the specified hostname. <P> Note that per <A
    /// HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC 6066</A>, the encoded server name value of a hostname is
    /// `StandardCharsets.US_ASCII`-compliant. In this method, `hostname` can be a user-friendly Internationalized
    /// Domain Name (IDN). `int)` is used to enforce the restrictions on ASCII characters in hostnames (see <A
    /// HREF="http://www.ietf.org/rfc/rfc3490.txt">RFC 3490</A>, <A HREF="http://www.ietf.org/rfc/rfc1122.txt">RFC
    /// 1122</A>, <A HREF="http://www.ietf.org/rfc/rfc1123.txt">RFC 1123</A>) and translate the `hostname` into ASCII
    /// Compatible Encoding (ACE), as: IDN.toASCII(hostname, IDN.USE_STD3_ASCII_RULES); <P> The `hostname` argument is
    /// illegal if it: `hostname` is empty, `hostname` ends with a trailing dot, `hostname` is not a valid
    /// Internationalized Domain Name (IDN) compliant with the RFC 3490 specification.
    this(string hostname)
    {
        // port:body javax.net.ssl.SNIHostName#<init>(String)
        assert(0, "port:body javax.net.ssl.SNIHostName#<init>(String)");
        // port:end-body
    }

    /// Creates an `SNIHostName` using the specified encoded value. <P> This method is normally used to parse the
    /// encoded name value in a requested SNI extension. <P> Per <A HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC
    /// 6066</A>, the encoded name value of a hostname is `StandardCharsets.US_ASCII`-compliant. However, in the
    /// previous version of the SNI extension ( <A HREF="http://www.ietf.org/rfc/rfc4366.txt">RFC 4366</A>), the encoded
    /// hostname is represented as a byte string using UTF-8 encoding. For the purpose of version tolerance, this method
    /// allows that the charset of `encoded` argument can be `StandardCharsets.UTF_8`, as well as
    /// `StandardCharsets.US_ASCII`. `IDN.toASCII(String)` is used to translate the `encoded` argument into ASCII
    /// Compatible Encoding (ACE) hostname. <P> It is strongly recommended that this constructor is only used to parse
    /// the encoded name value in a requested SNI extension. Otherwise, to comply with <A
    /// HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC 6066</A>, please always use `StandardCharsets.US_ASCII`-compliant
    /// charset and enforce the restrictions on ASCII characters in hostnames (see <A
    /// HREF="http://www.ietf.org/rfc/rfc3490.txt">RFC 3490</A>, <A HREF="http://www.ietf.org/rfc/rfc1122.txt">RFC
    /// 1122</A>, <A HREF="http://www.ietf.org/rfc/rfc1123.txt">RFC 1123</A>) for `encoded` argument, or use
    /// `SNIHostName.SNIHostName(String)` instead. <P> The `encoded` argument is illegal if it: `encoded` is empty,
    /// `encoded` ends with a trailing dot, `encoded` is not encoded in `StandardCharsets.US_ASCII` or
    /// `StandardCharsets.UTF_8`-compliant charset, `encoded` is not a valid Internationalized Domain Name (IDN)
    /// compliant with the RFC 3490 specification. <P> Note that the `encoded` byte array is cloned to protect against
    /// subsequent modification.
    this(byte[] encoded)
    {
        // port:body javax.net.ssl.SNIHostName#<init>(byte[])
        assert(0, "port:body javax.net.ssl.SNIHostName#<init>(byte[])");
        // port:end-body
    }

    /// Returns the `StandardCharsets.US_ASCII`-compliant hostname of this `SNIHostName` object. <P> Note that, per <A
    /// HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC 6066</A>, the returned hostname may be an internationalized
    /// domain name that contains A-labels. See <A HREF="http://www.ietf.org/rfc/rfc5890.txt">RFC 5890</A> for more
    /// information about the detailed A-label specification.
    string getAsciiName() const pure nothrow @nogc
    {
        return this.hostname;
    }

    /// Compares this server name to the specified object. <P> Per <A HREF="http://www.ietf.org/rfc/rfc6066.txt">RFC
    /// 6066</A>, DNS hostnames are case-insensitive. Two server hostnames are equal if, and only if, they have the same
    /// name type, and the hostnames are equal in a case-independent comparison.
    override bool equals(Object other)
    {
        // port:body javax.net.ssl.SNIHostName#equals(Object)
        assert(0, "port:body javax.net.ssl.SNIHostName#equals(Object)");
        // port:end-body
    }

    /// Returns a hash code value for this `SNIHostName`. <P> The hash code value is generated using the
    /// case-insensitive hostname of this `SNIHostName`.
    override int hashCode()
    {
        // port:body javax.net.ssl.SNIHostName#hashCode()
        assert(0, "port:body javax.net.ssl.SNIHostName#hashCode()");
        // port:end-body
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

    /// Creates an `SNIMatcher` object for `SNIHostName`s. <P> This method can be used by a server to verify the
    /// acceptable `SNIHostName`s. For example, SNIMatcher matcher =
    /// SNIHostName.createSNIMatcher("www\\.example\\.com"); will accept the hostname "www.example.com". SNIMatcher
    /// matcher = SNIHostName.createSNIMatcher("www\\.example\\.(com|org)"); will accept hostnames "www.example.com" and
    /// "www.example.org".
    static SNIMatcher createSNIMatcher(string regex)
    {
        // port:body javax.net.ssl.SNIHostName#createSNIMatcher(String)
        assert(0, "port:body javax.net.ssl.SNIHostName#createSNIMatcher(String)");
        // port:end-body
    }

    private void checkHostName()
    {
        // port:body javax.net.ssl.SNIHostName#checkHostName()
        assert(0, "port:body javax.net.ssl.SNIHostName#checkHostName()");
        // port:end-body
    }

    // port:pending javax.net.ssl.SNIHostName.SNIHostNameMatcher: a nested class (R13)
}
// port:end
