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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/net/ssl/
// SSLSession.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLSession`.
module flint.javax.net.ssl.sslsession;

import flint.javax.net.ssl.sslsessioncontext : SSLSessionContext;
import flint.engine.aot.any : Any;
import flint.java.security.cert.certificate : Certificate;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLSession sha256:4a440f83860f387d7cdd85f1288019a32d224cab66ef5013d7b8fd1927bcb06f
/// In SSL, sessions are used to describe an ongoing relationship between two entities. Each SSL connection involves one
/// session at a time, but that session may be used on many connections between those entities, simultaneously or
/// sequentially. The session used on a connection may also be replaced by a different session. Sessions are created, or
/// rejoined, as part of the SSL handshaking protocol. Sessions may be invalidated due to policies affecting security or
/// resource usage, or by an application explicitly calling `invalidate`. Session management policies are typically used
/// to tune performance. <P> In addition to the standard session attributes, SSL sessions expose these read-only
/// attributes: <UL> <LI> Peer Identity. Sessions are between a particular client and a particular server. The identity
/// of the peer may have been established as part of session setup. Peers are generally identified by X.509 certificate
/// chains. <LI> Cipher Suite Name. Cipher suites describe the kind of cryptographic protection that's used by
/// connections in a particular session. <LI> Peer Host. All connections in a session are between the same two hosts.
/// The address of the host on the other side of the connection is available. </UL> <P> Sessions may be explicitly
/// invalidated. Invalidation may also be done implicitly, when faced with certain kinds of errors.
interface SSLSession
{
    /// Returns the identifier assigned to this Session.
    byte[] getId();

    /// Returns the context in which this session is bound. <P> This context may be unavailable in some environments, in
    /// which case this method returns null. <P> If the context is available and there is a security manager installed,
    /// the caller may require permission to access it or a security exception may be thrown. In a Java environment, the
    /// security manager's `checkPermission` method is called with a `SSLPermission("getSSLSessionContext")` permission.
    SSLSessionContext getSessionContext();

    /// Returns the time at which this Session representation was created, in milliseconds since midnight, January 1,
    /// 1970 UTC.
    long getCreationTime();

    /// Returns the last time this Session representation was accessed by the session level infrastructure, in
    /// milliseconds since midnight, January 1, 1970 UTC. <P> Access indicates a new connection being established using
    /// session data. Application level operations, such as getting or setting a value associated with the session, are
    /// not reflected in this access time. <P> This information is particularly useful in session management policies.
    /// For example, a session manager thread could leave all sessions in a given context which haven't been used in a
    /// long time; or, the sessions might be sorted according to age to optimize some task.
    long getLastAccessedTime();

    /// Invalidates the session. <P> Future connections will not be able to resume or join this session. However, any
    /// existing connection using this session can continue to use the session until the connection is closed.
    void invalidate();

    /// Returns whether this session is valid and available for resuming or joining.
    bool isValid();

    /// Binds the specified `value` object into the session's application layer data with the given `name`. <P> Any
    /// existing binding using the same `name` is replaced. If the new (or existing) `value` implements the
    /// `SSLSessionBindingListener` interface, the object represented by `value` is notified appropriately. For security
    /// reasons, the same named values may not be visible across different access control contexts.
    void putValue(string name, Any value);

    /// Returns the object bound to the given name in the session's application layer data. Returns null if there is no
    /// such binding. For security reasons, the same named values may not be visible across different access control
    /// contexts.
    Any getValue(string name);

    /// Removes the object bound to the given name in the session's application layer data. Does nothing if there is no
    /// object bound to the given name. If the bound existing object implements the `SSLSessionBindingListener`
    /// interface, it is notified appropriately. For security reasons, the same named values may not be visible across
    /// different access control contexts.
    void removeValue(string name);

    /// Returns an array of the names of all the application layer data objects bound into the Session. For security
    /// reasons, the same named values may not be visible across different access control contexts.
    string[] getValueNames();

    /// Returns the identity of the peer which was established as part of defining the session. <P> Note: This method
    /// can be used only when using certificate-based cipher suites; using it with non-certificate-based cipher suites,
    /// such as Kerberos, will throw an SSLPeerUnverifiedException. <P> Note: The returned value may not be a valid
    /// certificate chain and should not be relied on for trust decisions.
    Certificate[] getPeerCertificates();

    /// Returns the certificate(s) that were sent to the peer during handshaking. <P> Note: This method is useful only
    /// when using certificate-based cipher suites. <P> When multiple certificates are available for use in a handshake,
    /// the implementation chooses what it considers the "best" certificate chain available, and transmits that to the
    /// other side. This method allows the caller to know which certificate chain was actually used.
    Certificate[] getLocalCertificates();

    /// Returns the name of the SSL cipher suite which is used for all connections in the session. <P> This defines the
    /// level of protection provided to the data sent on the connection, including the kind of encryption used and most
    /// aspects of how authentication is done.
    string getCipherSuite();

    /// Returns the standard name of the protocol used for all connections in the session. <P> This defines the protocol
    /// used in the connection.
    string getProtocol();

    /// Returns the host name of the peer in this session. <P> For the server, this is the client's host; and for the
    /// client, it is the server's host. The name may not be a fully qualified host name or even a host name at all as
    /// it may represent a string encoding of the peer's network address. If such a name is desired, it might be
    /// resolved through a name service based on the value returned by this method. <P> This value is not authenticated
    /// and should not be relied upon. It is mainly used as a hint for `SSLSession` caching strategies.
    string getPeerHost();

    /// Returns the port number of the peer in this session. <P> For the server, this is the client's port number; and
    /// for the client, it is the server's port number. <P> This value is not authenticated and should not be relied
    /// upon. It is mainly used as a hint for `SSLSession` caching strategies.
    int getPeerPort();

    /// Gets the current size of the largest SSL/TLS/DTLS packet that is expected when using this session. <P> An
    /// `SSLEngine` using this session may generate SSL/TLS/DTLS packets of any size up to and including the value
    /// returned by this method. All `SSLEngine` network buffers should be sized at least this large to avoid
    /// insufficient space problems when performing `wrap` and `unwrap` calls.
    int getPacketBufferSize();

    /// Gets the current size of the largest application data that is expected when using this session. <P> `SSLEngine`
    /// application data buffers must be large enough to hold the application data from any inbound network application
    /// data packet received. Typically, outbound application data buffers can be of any size.
    int getApplicationBufferSize();

    // port:pending javax.net.ssl.SSLSession#getLocalPrincipal(): type java.security.Principal is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLSession#getPeerCertificateChain(): type javax.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLSession#getPeerPrincipal(): type java.security.Principal is not mapped to a D symbol
}
// port:end
