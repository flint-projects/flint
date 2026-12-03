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
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.javax.net.ssl.snimatcher : SNIMatcher;
import flint.javax.net.ssl.sniservername : SNIServerName;
import flint.java.util.list : List;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLParameters sha256:5636bd4e8cbab2b9b3af09ca028a2c2b10b410216063317088e20ea283664942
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

    /// Constructs SSLParameters. The values of cipherSuites, protocols, cryptographic algorithm constraints, endpoint
    /// identification algorithm, signature schemes, server names and server name matchers are set to `null`;
    /// useCipherSuitesOrder, wantClientAuth and needClientAuth are set to `false`; enableRetransmissions is set to
    /// `true`; maximum network packet size is set to `0`.
    this()
    {
        // port:body javax.net.ssl.SSLParameters#<init>()
        assert(0, "port:body javax.net.ssl.SSLParameters#<init>()");
        // port:end-body
    }

    /// Constructs SSLParameters from the specified array of ciphersuites. Calling this constructor is equivalent to
    /// calling the no-args constructor followed by `setCipherSuites(cipherSuites);`. Note that the standard list of
    /// cipher suite names may be found in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification. Providers may support cipher suite names not found
    /// in this list.
    this(string[] cipherSuites)
    {
        // port:body javax.net.ssl.SSLParameters#<init>(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#<init>(String[])");
        // port:end-body
    }

    /// Constructs SSLParameters from the specified array of ciphersuites and protocols. Calling this constructor is
    /// equivalent to calling the no-args constructor followed by `setCipherSuites(cipherSuites);
    /// setProtocols(protocols);`. Note that the standard list of cipher suite names may be found in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification. Providers may support cipher suite names not found
    /// in this list.
    this(string[] cipherSuites, string[] protocols)
    {
        // port:body javax.net.ssl.SSLParameters#<init>(String[],String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#<init>(String[],String[])");
        // port:end-body
    }

    private static string[] clone(string[] s)
    {
        // port:body javax.net.ssl.SSLParameters#clone(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#clone(String[])");
        // port:end-body
    }

    /// Returns a copy of the array of ciphersuites or null if none have been set. <P> The returned array includes
    /// cipher suites from the list of standard cipher suite names in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification, and may also include other cipher suites that the
    /// provider supports.
    string[] getCipherSuites()
    {
        // port:body javax.net.ssl.SSLParameters#getCipherSuites()
        assert(0, "port:body javax.net.ssl.SSLParameters#getCipherSuites()");
        // port:end-body
    }

    /// Sets the array of ciphersuites.
    void setCipherSuites(string[] cipherSuites)
    {
        // port:body javax.net.ssl.SSLParameters#setCipherSuites(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#setCipherSuites(String[])");
        // port:end-body
    }

    /// Returns a copy of the array of protocols or null if none have been set.
    string[] getProtocols()
    {
        // port:body javax.net.ssl.SSLParameters#getProtocols()
        assert(0, "port:body javax.net.ssl.SSLParameters#getProtocols()");
        // port:end-body
    }

    /// Sets the array of protocols.
    void setProtocols(string[] protocols)
    {
        // port:body javax.net.ssl.SSLParameters#setProtocols(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#setProtocols(String[])");
        // port:end-body
    }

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

    /// Sets the desired `SNIServerName`s of the Server Name Indication (SNI) parameter. <P> This method is only useful
    /// to `SSLSocket`s or `SSLEngine`s operating in client mode. <P> Note that the `serverNames` list is cloned to
    /// protect against subsequent modification.
    final void setServerNames(List!(SNIServerName) serverNames)
    {
        // port:body javax.net.ssl.SSLParameters#setServerNames(List)
        assert(0, "port:body javax.net.ssl.SSLParameters#setServerNames(List)");
        // port:end-body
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

    /// Sets the `SNIMatcher`s of the Server Name Indication (SNI) parameter. <P> This method is only useful to
    /// `SSLSocket`s or `SSLEngine`s operating in server mode. <P> Note that the `matchers` collection is cloned to
    /// protect against subsequent modification.
    final void setSNIMatchers(Collection!(SNIMatcher) matchers)
    {
        // port:body javax.net.ssl.SSLParameters#setSNIMatchers(Collection)
        assert(0, "port:body javax.net.ssl.SSLParameters#setSNIMatchers(Collection)");
        // port:end-body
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

    /// Sets the prioritized array of application-layer protocol names that can be negotiated over the SSL/TLS/DTLS
    /// protocols. If application-layer protocols are supported by the underlying SSL/TLS implementation, this method
    /// configures which values can be negotiated by protocols such as <a href="http://www.ietf.org/rfc/rfc7301.txt">
    /// RFC 7301 </a>, the Application Layer Protocol Negotiation (ALPN). If this end of the connection is expected to
    /// offer application protocol values, all protocols configured by this method will be sent to the peer. If this end
    /// of the connection is expected to select the application protocol value, the `protocols` configured by this
    /// method are compared with those sent by the peer. The first matched value becomes the negotiated value. If none
    /// of the `protocols` were actually requested by the peer, the underlying protocol will determine what action to
    /// take. (For example, ALPN will send a `"no_application_protocol"` alert and terminate the connection.) The
    /// `String` values must be presented using the network byte representation expected by the peer. For example, if an
    /// ALPN `String` should be exchanged using `UTF-8`, the `String` should be converted to its `byte[]` representation
    /// and stored as a byte-oriented `String` before calling this method. <blockquote> // MEETEI MAYEK LETTERS HUK UN I
    /// (Unicode 0xabcd->0xabcf): 2 bytes byte[] bytes = "\u005cuabcd\u005cuabce\u005cuabcf"
    /// .getBytes(StandardCharsets.UTF_8); String HUK_UN_I = new String(bytes, StandardCharsets.ISO_8859_1); //
    /// 0x00-0xFF: 1 byte String rfc7301Grease8A = "\u005cu008A\u005cu008A"; SSLParameters p =
    /// sslSocket.getSSLParameters(); p.setApplicationProtocols(new String[] { "h2", "http/1.1", rfc7301Grease8A,
    /// HUK_UN_I}); sslSocket.setSSLParameters(p); </blockquote>
    void setApplicationProtocols(string[] protocols)
    {
        // port:body javax.net.ssl.SSLParameters#setApplicationProtocols(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#setApplicationProtocols(String[])");
        // port:end-body
    }

    /// Returns a prioritized array of signature scheme names that can be used over the SSL/TLS/DTLS protocols. Note
    /// that the standard list of signature scheme names are defined in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#signature-schemes"> Signature Schemes</a> section of the Java
    /// Security Standard Algorithm Names Specification. Providers may support signature schemes not defined in this
    /// list or may not use the recommended name for a certain signature scheme. The set of signature schemes that will
    /// be used over the SSL/TLS/DTLS connections is determined by the returned array of this method and the underlying
    /// provider-specific default signature schemes. If the returned array is `null`, then the underlying
    /// provider-specific default signature schemes will be used over the SSL/TLS/DTLS connections. If the returned
    /// array is empty (zero-length), then the signature scheme negotiation mechanism is turned off for SSL/TLS/DTLS
    /// protocols, and the connections may not be able to be established if the negotiation mechanism is required by a
    /// certain SSL/TLS/DTLS protocol. This parameter will override the underlying provider-specific default signature
    /// schemes. If the returned array is not `null` or empty (zero-length), then the signature schemes in the returned
    /// array will be used over the SSL/TLS/DTLS connections. This parameter will override the underlying
    /// provider-specific default signature schemes. This method returns the most recent value passed to
    /// `setSignatureSchemes` if that method has been called and otherwise returns the default signature schemes for
    /// connection populated objects, or `null` for pre-populated objects.
    string[] getSignatureSchemes()
    {
        // port:body javax.net.ssl.SSLParameters#getSignatureSchemes()
        assert(0, "port:body javax.net.ssl.SSLParameters#getSignatureSchemes()");
        // port:end-body
    }

    /// Sets the prioritized array of signature scheme names that can be used over the SSL/TLS/DTLS protocols. Note that
    /// the standard list of signature scheme names are defined in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#signature-schemes"> Signature Schemes</a> section of the Java
    /// Security Standard Algorithm Names Specification. Providers may support signature schemes not defined in this
    /// list or may not use the recommended name for a certain signature scheme. The set of signature schemes that will
    /// be used over the SSL/TLS/DTLS connections is determined by the input parameter `signatureSchemes` array and the
    /// underlying provider-specific default signature schemes. See `getSignatureSchemes` for specific details on how
    /// the parameters are used in SSL/TLS/DTLS connections.
    void setSignatureSchemes(string[] signatureSchemes)
    {
        // port:body javax.net.ssl.SSLParameters#setSignatureSchemes(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#setSignatureSchemes(String[])");
        // port:end-body
    }

    /// Returns a prioritized array of key exchange named groups names that can be used over the SSL/TLS/DTLS protocols.
    /// Note that the standard list of key exchange named groups are defined in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#named-groups"> Named Groups</a> section of the Java Security
    /// Standard Algorithm Names Specification. Providers may support named groups not defined in this list or may not
    /// use the recommended name for a certain named group. The set of named groups that will be used over the
    /// SSL/TLS/DTLS connections is determined by the returned array of this method and the underlying provider-specific
    /// default named groups. If the returned array is `null`, then the underlying provider-specific default named
    /// groups will be used over the SSL/TLS/DTLS connections. If the returned array is empty (zero-length), then the
    /// named group negotiation mechanism is turned off for SSL/TLS/DTLS protocols, and the connections may not be able
    /// to be established if the negotiation mechanism is required by a certain SSL/TLS/DTLS protocol. This parameter
    /// will override the underlying provider-specific default name groups. If the returned array is not `null` or empty
    /// (zero-length), then the named groups in the returned array will be used over the SSL/TLS/DTLS connections. This
    /// parameter will override the underlying provider-specific default named groups. This method returns the most
    /// recent value passed to `setNamedGroups` if that method has been called and otherwise returns the default named
    /// groups for connection populated objects, or `null` for pre-populated objects.
    string[] getNamedGroups()
    {
        // port:body javax.net.ssl.SSLParameters#getNamedGroups()
        assert(0, "port:body javax.net.ssl.SSLParameters#getNamedGroups()");
        // port:end-body
    }

    /// Sets the prioritized array of key exchange named groups names that can be used over the SSL/TLS/DTLS protocols.
    /// Note that the standard list of key exchange named groups are defined in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#named-groups"> Named Groups</a> section of the Java Security
    /// Standard Algorithm Names Specification. Providers may support named groups not defined in this list or may not
    /// use the recommended name for a certain named group. The set of named groups that will be used over the
    /// SSL/TLS/DTLS connections is determined by the input parameter `namedGroups` array and the underlying
    /// provider-specific default named groups. See `getNamedGroups` for specific details on how the parameters are used
    /// in SSL/TLS/DTLS connections.
    void setNamedGroups(string[] namedGroups)
    {
        // port:body javax.net.ssl.SSLParameters#setNamedGroups(String[])
        assert(0, "port:body javax.net.ssl.SSLParameters#setNamedGroups(String[])");
        // port:end-body
    }
}
// port:end
