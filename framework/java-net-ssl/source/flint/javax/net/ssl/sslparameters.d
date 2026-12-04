/*
 * Copyright (c) 2005, 2022, Oracle and/or its affiliates. All rights reserved.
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
// SSLParameters.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLParameters`.
module flint.javax.net.ssl.sslparameters;

import flint.java.security.algorithmconstraints : AlgorithmConstraints;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.javax.net.ssl.snimatcher : SNIMatcher;
import flint.javax.net.ssl.sniservername : SNIServerName;
import flint.java.util.list : List;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLParameters sha256:4b81894929af015c5de8d96204889f5e2cef8a5b700cc4a360aa95ad937af2bb
/// Encapsulates parameters for an SSL/TLS/DTLS connection. The parameters are the list of ciphersuites to be accepted
/// in an SSL/TLS/DTLS handshake, the list of protocols to be allowed, the endpoint identification algorithm during
/// SSL/TLS/DTLS handshaking, the Server Name Indication (SNI), the maximum network packet size, the algorithm
/// constraints, the signature schemes, the key exchange named groups and whether SSL/TLS/DTLS servers should request or
/// require client authentication, etc. `SSLParameter` objects can be created via the constructors in this class, and
/// can be described as pre-populated objects. `SSLParameter` objects can also be obtained using the
/// `getSSLParameters()` methods in `SSLSocket` and `SSLServerSocket` and `SSLEngine` or the `getDefaultSSLParameters()`
/// and `getSupportedSSLParameters()` methods in `SSLContext`, and can be described as connection populated objects.
/// SSLParameters can be applied to a connection via the methods `SSLSocket.setSSLParameters()` and
/// `SSLServerSocket.setSSLParameters()` and `SSLEngine.setSSLParameters()`. For example: <blockquote> SSLParameters p =
/// sslSocket.getSSLParameters(); p.setProtocols(new String[] { "TLSv1.2" }); p.setCipherSuites( new String[] {
/// "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256", ... }); p.setApplicationProtocols(new String[] {"h2", "http/1.1"});
/// sslSocket.setSSLParameters(p); </blockquote>
class SSLParameters
{
    private string[] cipherSuites;
    private string[] protocols;
    private bool wantClientAuth;
    private bool needClientAuth;
    private string identificationAlgorithm;
    private AlgorithmConstraints algorithmConstraints;
    private List!(SNIServerName) sniNames = null;
    private Collection!(SNIMatcher) sniMatchers = null;
    private bool preferLocalCipherSuites;
    private bool enableRetransmissions = true;
    private int maximumPacketSize = 0;
    private string[] applicationProtocols;
    private string[] signatureSchemes = null;
    private string[] namedGroups = null;

    @disable this();

    /// Returns whether client authentication should be requested.
    bool getWantClientAuth() const pure nothrow @nogc
    {
        return this.wantClientAuth;
    }

    /// Sets whether client authentication should be requested. Calling this method clears the `needClientAuth` flag.
    void setWantClientAuth(bool wantClientAuth)
    {
        // port:translated javax.net.ssl.SSLParameters#setWantClientAuth(boolean): B2 B3 B9
        this.wantClientAuth = wantClientAuth;
        needClientAuth = false;
    }

    /// Returns whether client authentication should be required.
    bool getNeedClientAuth() const pure nothrow @nogc
    {
        return this.needClientAuth;
    }

    /// Sets whether client authentication should be required. Calling this method clears the `wantClientAuth` flag.
    void setNeedClientAuth(bool needClientAuth)
    {
        // port:translated javax.net.ssl.SSLParameters#setNeedClientAuth(boolean): B2 B3 B9
        wantClientAuth = false;
        this.needClientAuth = needClientAuth;
    }

    /// Returns the cryptographic algorithm constraints.
    AlgorithmConstraints getAlgorithmConstraints() pure nothrow @nogc
    {
        return this.algorithmConstraints;
    }

    /// Sets the cryptographic algorithm constraints, which will be used in addition to any configured by the runtime
    /// environment. If the `constraints` parameter is non-null, every cryptographic algorithm, key and algorithm
    /// parameters used in the SSL/TLS/DTLS handshake must be permitted by the constraints.
    void setAlgorithmConstraints(AlgorithmConstraints constraints)
    {
        // port:translated javax.net.ssl.SSLParameters#setAlgorithmConstraints(AlgorithmConstraints): B3 B9
        algorithmConstraints = constraints;
    }

    /// Gets the endpoint identification algorithm.
    string getEndpointIdentificationAlgorithm() const pure nothrow @nogc
    {
        return this.identificationAlgorithm;
    }

    /// Sets the endpoint identification algorithm. If the `algorithm` parameter is non-null or non-empty, the endpoint
    /// identification/verification procedures must be handled during SSL/TLS/DTLS handshaking. This is to prevent
    /// man-in-the-middle attacks.
    void setEndpointIdentificationAlgorithm(string algorithm)
    {
        this.identificationAlgorithm = algorithm;
    }

    /// Returns a `List` containing all `SNIServerName`s of the Server Name Indication (SNI) parameter, or null if none
    /// has been set. <P> This method is only useful to `SSLSocket`s or `SSLEngine`s operating in client mode. <P> For
    /// SSL/TLS/DTLS connections, the underlying SSL/TLS/DTLS provider may specify a default value for a certain server
    /// name type. In client mode, it is recommended that, by default, providers should include the server name
    /// indication whenever the server can be located by a supported server name type. <P> It is recommended that
    /// providers initialize default Server Name Indications when creating `SSLSocket`/`SSLEngine`s. In the following
    /// examples, the server name may be represented by an instance of `SNIHostName` which has been initialized with the
    /// hostname "www.example.com" and type `StandardConstants.SNI_HOST_NAME`. Socket socket =
    /// sslSocketFactory.createSocket("www.example.com", 443); or SSLEngine engine =
    /// sslContext.createSSLEngine("www.example.com", 443);
    final List!(SNIServerName) getServerNames() pure nothrow @nogc
    {
        return this.sniNames;
    }

    /// Returns a `Collection` containing all `SNIMatcher`s of the Server Name Indication (SNI) parameter, or null if
    /// none has been set. <P> This method is only useful to `SSLSocket`s or `SSLEngine`s operating in server mode. <P>
    /// For better interoperability, providers generally will not define default matchers so that by default servers
    /// will ignore the SNI extension and continue the handshake.
    final Collection!(SNIMatcher) getSNIMatchers() pure nothrow @nogc
    {
        return this.sniMatchers;
    }

    /// Sets whether the local cipher suites preference should be honored.
    final void setUseCipherSuitesOrder(bool honorOrder)
    {
        this.preferLocalCipherSuites = honorOrder;
    }

    /// Returns whether the local cipher suites preference should be honored.
    final bool getUseCipherSuitesOrder() const pure nothrow @nogc
    {
        return this.preferLocalCipherSuites;
    }

    /// Sets whether DTLS handshake retransmissions should be enabled. This method only applies to DTLS.
    void setEnableRetransmissions(bool enableRetransmissions)
    {
        this.enableRetransmissions = enableRetransmissions;
    }

    /// Returns whether DTLS handshake retransmissions should be enabled. This method only applies to DTLS.
    bool getEnableRetransmissions() const pure nothrow @nogc
    {
        return this.enableRetransmissions;
    }

    /// Sets the maximum expected network packet size in bytes for SSL/TLS/DTLS records.
    void setMaximumPacketSize(int maximumPacketSize)
    {
        // port:translated javax.net.ssl.SSLParameters#setMaximumPacketSize(int): B2 B3 B5 B7 B9 B11
        if (maximumPacketSize < 0)
        {
            throw new IllegalArgumentException("The maximum packet size cannot be negative");
        }
        this.maximumPacketSize = maximumPacketSize;
    }

    /// Returns the maximum expected network packet size in bytes for SSL/TLS/DTLS records.
    int getMaximumPacketSize() const pure nothrow @nogc
    {
        return this.maximumPacketSize;
    }

    /// Returns a prioritized array of application-layer protocol names that can be negotiated over the SSL/TLS/DTLS
    /// protocols. The array could be empty (zero-length), in which case protocol indications will not be used. This
    /// method will return a new array each time it is invoked.
    string[] getApplicationProtocols()
    {
        // port:translated javax.net.ssl.SSLParameters#getApplicationProtocols(): B1 B3 B12 B31
        return applicationProtocols.dup;
    }

    // port:pending javax.net.ssl.SSLParameters#<init>(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#<init>(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#<init>(String[],String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#clone(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#getCipherSuites(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#getNamedGroups(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#getProtocols(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#getSignatureSchemes(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setApplicationProtocols(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setCipherSuites(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setNamedGroups(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setProtocols(String[]): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setSNIMatchers(Collection): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setServerNames(List): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLParameters#setSignatureSchemes(String[]): the body is not written yet (--strip-pending)
}
// port:end
