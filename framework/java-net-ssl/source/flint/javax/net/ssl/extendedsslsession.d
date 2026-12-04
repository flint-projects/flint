/*
 * Copyright (c) 2010, 2020, Oracle and/or its affiliates. All rights reserved.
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
// ExtendedSSLSession.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.ExtendedSSLSession`.
module flint.javax.net.ssl.extendedsslsession;

import flint.javax.net.ssl.sniservername : SNIServerName;
import flint.javax.net.ssl.sslsession : SSLSession;
import flint.java.util.list : List;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.ExtendedSSLSession sha256:1f776424248c905ca7f65f5122e3f4a536484345e378a109524fbf0c084eff6d
/// Extends the `SSLSession` interface to support additional session attributes.
abstract class ExtendedSSLSession : SSLSession
{
    /// Obtains an array of supported signature algorithms that the local side is willing to use. Note: this method is
    /// used to indicate to the peer which signature algorithms may be used for digital signatures in TLS/DTLS 1.2. It
    /// is not meaningful for TLS/DTLS versions prior to 1.2. The signature algorithm name must be a standard Java
    /// Security name (such as "SHA1withRSA", "SHA256withECDSA", and so on). See the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html"> Java Security Standard Algorithm Names</a> document for
    /// information about standard algorithm names. Note: the local supported signature algorithms should conform to the
    /// algorithm constraints specified by `getAlgorithmConstraints()` method in `SSLParameters`.
    abstract string[] getLocalSupportedSignatureAlgorithms();

    /// Obtains an array of supported signature algorithms that the peer is able to use. Note: this method is used to
    /// indicate to the local side which signature algorithms may be used for digital signatures in TLS/DTLS 1.2. It is
    /// not meaningful for TLS/DTLS versions prior to 1.2. The signature algorithm name must be a standard Java Security
    /// name (such as "SHA1withRSA", "SHA256withECDSA", and so on). See the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html"> Java Security Standard Algorithm Names</a> document for
    /// information about standard algorithm names.
    abstract string[] getPeerSupportedSignatureAlgorithms();

    /// Obtains a `List` containing all `SNIServerName`s of the requested Server Name Indication (SNI) extension. <P> In
    /// server mode, unless the return `List` is empty, the server should use the requested server names to guide its
    /// selection of an appropriate authentication certificate, and/or other aspects of security policy. <P> In client
    /// mode, unless the return `List` is empty, the client should use the requested server names to guide its endpoint
    /// identification of the peer's identity, and/or other aspects of security policy.
    List!(SNIServerName) getRequestedServerNames()
    {
        // port:translated javax.net.ssl.ExtendedSSLSession#getRequestedServerNames(): B11
        throw new UnsupportedOperationException();
    }

    /// Returns a `List` containing DER-encoded OCSP responses (using the ASN.1 type OCSPResponse defined in RFC 6960)
    /// for the client to verify status of the server's certificate during handshaking. <P> This method only applies to
    /// certificate-based server authentication. An `X509ExtendedTrustManager` will use the returned value for server
    /// certificate validation.
    List!(byte[]) getStatusResponses()
    {
        // port:translated javax.net.ssl.ExtendedSSLSession#getStatusResponses(): B11
        throw new UnsupportedOperationException();
    }
}

@("port:oracle javax.net.ssl.ExtendedSSLSession#getRequestedServerNames()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, ExtendedSSLSession)];
    storage[] = __traits(initSymbol, ExtendedSSLSession)[];
    auto self = cast(ExtendedSSLSession) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.ExtendedSSLSession.getRequestedServerNames())));
}

@("port:oracle javax.net.ssl.ExtendedSSLSession#getStatusResponses()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, ExtendedSSLSession)];
    storage[] = __traits(initSymbol, ExtendedSSLSession)[];
    auto self = cast(ExtendedSSLSession) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.ExtendedSSLSession.getStatusResponses())));
}
// port:end
