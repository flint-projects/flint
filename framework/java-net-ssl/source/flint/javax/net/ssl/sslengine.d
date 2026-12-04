/*
 * Copyright (c) 2003, 2022, Oracle and/or its affiliates. All rights reserved.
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
// SSLEngine.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLEngine`.
module flint.javax.net.ssl.sslengine;

import flint.java.lang.runnable : Runnable;
import flint.javax.net.ssl.sslsession : SSLSession;
import flint.java.util.set : Set;
import flint.engine.aot.any : Any;
import flint.javax.net.ssl.sslparameters : SSLParameters;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.list : List;
import flint.java.util.function_ : BiFunction;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLEngine sha256:67435f308a11fabe56836de0e5692dc18a09bf00f966cd777e7458e7b2129b1a
/// A class which enables secure communications using protocols such as the Secure Sockets Layer (SSL) or <A
/// HREF="http://www.ietf.org/rfc/rfc2246.txt"> IETF RFC 2246 "Transport Layer Security" (TLS) </A> protocols, but is
/// transport independent. <P> The secure communications modes include: <UL> <LI> Integrity Protection. SSL/TLS/DTLS
/// protects against modification of messages by an active wiretapper. <LI> Authentication. In most modes, SSL/TLS/DTLS
/// provides peer authentication. Servers are usually authenticated, and clients may be authenticated as requested by
/// servers. <LI> Confidentiality (Privacy Protection). In most modes, SSL/TLS/DTLS encrypts data being sent between
/// client and server. This protects the confidentiality of data, so that passive wiretappers won't see sensitive data
/// such as financial information or personal information of many kinds. </UL> These kinds of protection are specified
/// by a "cipher suite", which is a combination of cryptographic algorithms used by a given SSL connection. During the
/// negotiation process, the two endpoints must agree on a cipher suite that is available in both environments. If there
/// is no such suite in common, no SSL connection can be established, and no data can be exchanged. <P> The cipher suite
/// used is established by a negotiation process called "handshaking". The goal of this process is to create or rejoin a
/// "session", which may protect many connections over time. After handshaking has completed, you can access session
/// attributes by using the `getSession()` method. <P> The `SSLSocket` class provides much of the same security
/// functionality, but all the inbound and outbound data is automatically transported using the underlying `Socket`,
/// which by design uses a blocking model. While this is appropriate for many applications, this model does not provide
/// the scalability required by large servers. <P> The primary distinction of an `SSLEngine` is that it operates on
/// inbound and outbound byte streams, independent of the transport mechanism. It is the responsibility of the
/// `SSLEngine` user to arrange for reliable I/O transport to the peer. By separating the SSL/TLS/DTLS abstraction from
/// the I/O transport mechanism, the `SSLEngine` can be used for a wide variety of I/O types, such as `non-blocking I/O
/// (polling)`, `selectable non-blocking I/O`, `Socket` and the traditional Input/OutputStreams, local `ByteBuffers` or
/// byte arrays, <A HREF="http://www.jcp.org/en/jsr/detail?id=203"> future asynchronous I/O models </A>, and so on. <P>
/// At a high level, the `SSLEngine` appears thus: app data | ^ | | | v | | +----+-----|-----+----+ | | | | SSL|Engine |
/// wrap() | | | unwrap() | OUTBOUND | INBOUND | | | | +----+-----|-----+----+ | | ^ | | | v | net data Application data
/// (also known as plaintext or cleartext) is data which is produced or consumed by an application. Its counterpart is
/// network data, which consists of either handshaking and/or ciphertext (encrypted) data, and destined to be
/// transported via an I/O mechanism. Inbound data is data which has been received from the peer, and outbound data is
/// destined for the peer. <P> (In the context of an `SSLEngine`, the term "handshake data" is taken to mean any data
/// exchanged to establish and control a secure connection. Handshake data includes the SSL/TLS/DTLS messages "alert",
/// "change_cipher_spec," and "handshake.") <P> There are five distinct phases to an `SSLEngine`. <OL> Creation - The
/// `SSLEngine` has been created and initialized, but has not yet been used. During this phase, an application may set
/// any `SSLEngine`-specific settings (enabled cipher suites, whether the `SSLEngine` should handshake in client or
/// server mode, and so on). Once handshaking has begun, though, any new settings (except client/server mode, see below)
/// will be used for the next handshake. Initial Handshake - The initial handshake is a procedure by which the two peers
/// exchange communication parameters until an SSLSession is established. Application data can not be sent during this
/// phase. Application Data - Once the communication parameters have been established and the handshake is complete,
/// application data may flow through the `SSLEngine`. Outbound application messages are encrypted and integrity
/// protected, and inbound messages reverse the process. Rehandshaking - Either side may request a renegotiation of the
/// session at any time during the Application Data phase. New handshaking data can be intermixed among the application
/// data. Before starting the rehandshake phase, the application may reset the SSL/TLS/DTLS communication parameters
/// such as the list of enabled ciphersuites and whether to use client authentication, but can not change between
/// client/server modes. As before, once handshaking has begun, any new `SSLEngine` configuration settings will not be
/// used until the next handshake. Closure - When the connection is no longer needed, the client and the server
/// applications should each close both sides of their respective connections. For `SSLEngine` objects, an application
/// should call `SSLEngine.closeOutbound()` and send any remaining messages to the peer. Likewise, an application should
/// receive any remaining messages from the peer before calling `SSLEngine.closeInbound()`. The underlying transport
/// mechanism can then be closed after both sides of the `SSLEngine` have been closed. If the connection is not closed
/// in an orderly manner (for example `SSLEngine.closeInbound()` is called before the peer's write closure notification
/// has been received), exceptions will be raised to indicate that an error has occurred. Once an engine is closed, it
/// is not reusable: a new `SSLEngine` must be created. </OL> An `SSLEngine` is created by calling
/// `SSLContext.createSSLEngine()` from an initialized `SSLContext`. Any configuration parameters should be set before
/// making the first call to `wrap()`, `unwrap()`, or `beginHandshake()`. These methods all trigger the initial
/// handshake. <P> Data moves through the engine by calling `ByteBuffer) wrap()` or `ByteBuffer) unwrap()` on outbound
/// or inbound data, respectively. Depending on the state of the `SSLEngine`, a `wrap()` call may consume application
/// data from the source buffer and may produce network data in the destination buffer. The outbound data may contain
/// application and/or handshake data. A call to `unwrap()` will examine the source buffer and may advance the handshake
/// if the data is handshaking information, or may place application data in the destination buffer if the data is
/// application. The state of the underlying SSL/TLS/DTLS algorithm will determine when data is consumed and produced.
/// <P> Calls to `wrap()` and `unwrap()` return an `SSLEngineResult` which indicates the status of the operation, and
/// (optionally) how to interact with the engine to make progress. <P> The `SSLEngine` produces/consumes complete
/// SSL/TLS/DTLS packets only, and does not store application data internally between calls to `wrap()/unwrap()`. Thus
/// input and output `ByteBuffer`s must be sized appropriately to hold the maximum record that can be produced. Calls to
/// `SSLSession.getPacketBufferSize()` and `SSLSession.getApplicationBufferSize()` should be used to determine the
/// appropriate buffer sizes. The size of the outbound application data buffer generally does not matter. If buffer
/// conditions do not allow for the proper consumption/production of data, the application must determine (via
/// `SSLEngineResult`) and correct the problem, and then try the call again. <P> For example, `unwrap()` will return a
/// `SSLEngineResult.Status.BUFFER_OVERFLOW` result if the engine determines that there is not enough destination buffer
/// space available. Applications should call `SSLSession.getApplicationBufferSize()` and compare that value with the
/// space available in the destination buffer, enlarging the buffer if necessary. Similarly, if `unwrap()` were to
/// return a `SSLEngineResult.Status.BUFFER_UNDERFLOW`, the application should call `SSLSession.getPacketBufferSize()`
/// to ensure that the source buffer has enough room to hold a record (enlarging if necessary), and then obtain more
/// inbound data. `SSLEngineResult r = engine.unwrap(src, dst); switch (r.getStatus()) { case BUFFER_OVERFLOW: // Could
/// attempt to drain the dst buffer of any already obtained // data, but we'll just increase it to the size needed. int
/// appSize = engine.getSession().getApplicationBufferSize(); ByteBuffer b = ByteBuffer.allocate(appSize +
/// dst.position()); dst.flip(); b.put(dst); dst = b; // retry the operation. break; case BUFFER_UNDERFLOW: int netSize
/// = engine.getSession().getPacketBufferSize(); // Resize buffer if needed. if (netSize > src.capacity()) { ByteBuffer
/// b = ByteBuffer.allocate(netSize); src.flip(); b.put(src); src = b;` // Obtain more inbound network data for src, //
/// then retry the operation. break; // other cases: CLOSED, OK. } } <P> Unlike `SSLSocket`, all methods of SSLEngine
/// are non-blocking. `SSLEngine` implementations may require the results of tasks that may take an extended period of
/// time to complete, or may even block. For example, a TrustManager may need to connect to a remote certificate
/// validation service, or a KeyManager might need to prompt a user to determine which certificate to use as part of
/// client authentication. Additionally, creating cryptographic signatures and verifying them can be slow, seemingly
/// blocking. <P> For any operation which may potentially block, the `SSLEngine` will create a `java.lang.Runnable`
/// delegated task. When `SSLEngineResult` indicates that a delegated task result is needed, the application must call
/// `getDelegatedTask()` to obtain an outstanding delegated task and call its `run()` method (possibly using a different
/// thread depending on the compute strategy). The application should continue obtaining delegated tasks until no more
/// exist, and try the original operation again. <P> At the end of a communication session, applications should properly
/// close the SSL/TLS/DTLS link. The SSL/TLS/DTLS protocols have closure handshake messages, and these messages should
/// be communicated to the peer before releasing the `SSLEngine` and closing the underlying transport mechanism. A close
/// can be initiated by one of: an SSLException, an inbound closure handshake message, or one of the close methods. In
/// all cases, closure handshake messages are generated by the engine, and `wrap()` should be repeatedly called until
/// the resulting `SSLEngineResult`'s status returns "CLOSED", or `isOutboundDone()` returns true. All data obtained
/// from the `wrap()` method should be sent to the peer. <P> `closeOutbound()` is used to signal the engine that the
/// application will not be sending any more data. <P> A peer will signal its intent to close by sending its own closure
/// handshake message. After this message has been received and processed by the local `SSLEngine`'s `unwrap()` call,
/// the application can detect the close by calling `unwrap()` and looking for a `SSLEngineResult` with status "CLOSED",
/// or if `isInboundDone()` returns true. If for some reason the peer closes the communication link without sending the
/// proper SSL/TLS/DTLS closure message, the application can detect the end-of-stream and can signal the engine via
/// `closeInbound()` that there will no more inbound messages to process. Some applications might choose to require
/// orderly shutdown messages from a peer, in which case they can check that the closure was generated by a handshake
/// message and not by an end-of-stream condition. <P> There are two groups of cipher suites which you will need to know
/// about when managing cipher suites: <UL> <LI> Supported cipher suites: all the suites which are supported by the SSL
/// implementation. This list is reported using `getSupportedCipherSuites()`. <LI> Enabled cipher suites, which may be
/// fewer than the full set of supported suites. This group is set using the `setEnabledCipherSuites(String[])` method,
/// and queried using the `getEnabledCipherSuites()` method. Initially, a default set of cipher suites will be enabled
/// on a new engine that represents the minimum suggested configuration. </UL> Implementation defaults require that only
/// cipher suites which authenticate servers and provide confidentiality be enabled by default. Only if both sides
/// explicitly agree to unauthenticated and/or non-private (unencrypted) communications will such a cipher suite be
/// selected. <P> Each SSL/TLS/DTLS connection must have one client and one server, thus each endpoint must decide which
/// role to assume. This choice determines who begins the handshaking process as well as which type of messages should
/// be sent by each party. The method `setUseClientMode(boolean)` configures the mode. Note that the default mode for a
/// new `SSLEngine` is provider-specific. Applications should set the mode explicitly before invoking other methods of
/// the `SSLEngine`. Once the initial handshaking has started, an `SSLEngine` can not switch between client and server
/// modes, even when performing renegotiations. <P> The ApplicationProtocol `String` values returned by the methods in
/// this class are in the network byte representation sent by the peer. The bytes could be directly compared, or
/// converted to its Unicode `String` format for comparison. <blockquote> String networkString =
/// sslEngine.getHandshakeApplicationProtocol(); byte[] bytes = networkString.getBytes(StandardCharsets.ISO_8859_1); //
/// // Match using bytes: // // "http/1.1" (7-bit ASCII values same in UTF-8) // MEETEI MAYEK LETTERS "HUK UN I"
/// (Unicode 0xabcd->0xabcf) // String HTTP1_1 = "http/1.1"; byte[] HTTP1_1_BYTES =
/// HTTP1_1.getBytes(StandardCharsets.UTF_8); byte[] HUK_UN_I_BYTES = new byte[] { (byte) 0xab, (byte) 0xcd, (byte)
/// 0xab, (byte) 0xce, (byte) 0xab, (byte) 0xcf}; if ((Arrays.compare(bytes, HTTP1_1_BYTES) == 0 ) ||
/// Arrays.compare(bytes, HUK_UN_I_BYTES) == 0) { ... } // // Alternatively match using string.equals() if we know the
/// ALPN value // was encoded from a `String` using a certain character set, // for example `UTF-8`. The ALPN value must
/// first be properly // decoded to a Unicode `String` before use. // String unicodeString = new String(bytes,
/// StandardCharsets.UTF_8); if (unicodeString.equals(HTTP1_1) ||
/// unicodeString.equals("\u005cuabcd\u005cuabce\u005cuabcf")) { ... } </blockquote> <P> Applications might choose to
/// process delegated tasks in different threads. When an `SSLEngine` is created, the current
/// `java.security.AccessControlContext` is saved. All future delegated tasks will be processed using this context: that
/// is, all access control decisions will be made using the context captured at engine creation. <HR> <B>Concurrency
/// Notes</B>: There are two concurrency issues to be aware of: <OL> The `wrap()` and `unwrap()` methods may execute
/// concurrently of each other. The SSL/TLS/DTLS protocols employ ordered packets. Applications must take care to ensure
/// that generated packets are delivered in sequence. If packets arrive out-of-order, unexpected or fatal results may
/// occur. <P> For example: synchronized (outboundLock) { sslEngine.wrap(src, dst); outboundQueue.put(dst); } As a
/// corollary, two threads must not attempt to call the same method (either `wrap()` or `unwrap()`) concurrently,
/// because there is no way to guarantee the eventual packet ordering. </OL>
abstract class SSLEngine
{
    private string peerHost = null;
    private int peerPort = -1;

    /// Constructor for an `SSLEngine` providing no hints for an internal session reuse strategy.
    protected this()
    {
    }

    /// Constructor for an `SSLEngine`. <P> `SSLEngine` implementations may use the `peerHost` and `peerPort` parameters
    /// as hints for their internal session reuse strategy. <P> Some cipher suites (such as Kerberos) require remote
    /// hostname information. Implementations of this class should use this constructor to use Kerberos. <P> The
    /// parameters are not authenticated by the `SSLEngine`.
    protected this(string peerHost, int peerPort)
    {
        this.peerHost = peerHost;
        this.peerPort = peerPort;
    }

    /// Returns the host name of the peer. <P> Note that the value is not authenticated, and should not be relied upon.
    string getPeerHost() const pure nothrow @nogc
    {
        return this.peerHost;
    }

    /// Returns the port number of the peer. <P> Note that the value is not authenticated, and should not be relied
    /// upon.
    int getPeerPort() const pure nothrow @nogc
    {
        return this.peerPort;
    }

    /// Returns a delegated `Runnable` task for this `SSLEngine`. <P> `SSLEngine` operations may require the results of
    /// operations that block, or may take an extended period of time to complete. This method is used to obtain an
    /// outstanding `java.lang.Runnable` operation (task). Each task must be assigned a thread (possibly the current) to
    /// perform the `run` operation. Once the `run` method returns, the `Runnable` object is no longer needed and may be
    /// discarded. <P> Delegated tasks run in the `AccessControlContext` in place when this object was created. <P> A
    /// call to this method will return each outstanding task exactly once. <P> Multiple delegated tasks can be run in
    /// parallel.
    abstract Runnable getDelegatedTask();

    /// Signals that no more inbound network data will be sent to this `SSLEngine`. <P> If the application initiated the
    /// closing process by calling `closeOutbound()`, under some circumstances it is not required that the initiator
    /// wait for the peer's corresponding close message. (See section 7.2.1 of the TLS specification (<A
    /// HREF="http://www.ietf.org/rfc/rfc2246.txt">RFC 2246</A>) for more information on waiting for closure alerts.) In
    /// such cases, this method need not be called. <P> But if the application did not initiate the closure process, or
    /// if the circumstances above do not apply, this method should be called whenever the end of the SSL/TLS/DTLS data
    /// stream is reached. This ensures closure of the inbound side, and checks that the peer followed the SSL/TLS/DTLS
    /// close procedure properly, thus detecting possible truncation attacks. <P> This method is idempotent: if the
    /// inbound side has already been closed, this method does not do anything. <P> `ByteBuffer) wrap()` should be
    /// called to flush any remaining handshake data.
    abstract void closeInbound();

    /// Returns whether `ByteBuffer)` will accept any more inbound data messages.
    abstract bool isInboundDone();

    /// Signals that no more outbound application data will be sent on this `SSLEngine`. <P> This method is idempotent:
    /// if the outbound side has already been closed, this method does not do anything. <P> `ByteBuffer)` should be
    /// called to flush any remaining handshake data.
    abstract void closeOutbound();

    /// Returns whether `ByteBuffer)` will produce any more outbound data messages. <P> Note that during the closure
    /// phase, a `SSLEngine` may generate handshake closure data that must be sent to the peer. `wrap()` must be called
    /// to generate this data. When this method returns true, no more outbound data will be created.
    abstract bool isOutboundDone();

    /// Returns the names of the cipher suites which could be enabled for use on this engine. Normally, only a subset of
    /// these will actually be enabled by default, since this list may include cipher suites which do not meet quality
    /// of service requirements for those defaults. Such cipher suites might be useful in specialized applications. <P>
    /// The returned array includes cipher suites from the list of standard cipher suite names in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification, and may also include other cipher suites that the
    /// provider supports.
    abstract string[] getSupportedCipherSuites();

    /// Returns the names of the SSL cipher suites which are currently enabled for use on this engine. When an SSLEngine
    /// is first created, all enabled cipher suites support a minimum quality of service. Thus, in some environments
    /// this value might be empty. <P> Note that even if a suite is enabled, it may never be used. This can occur if the
    /// peer does not support it, or its use is restricted, or the requisite certificates (and private keys) for the
    /// suite are not available, or an anonymous suite is enabled but authentication is required. <P> The returned array
    /// includes cipher suites from the list of standard cipher suite names in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification, and may also include other cipher suites that the
    /// provider supports.
    abstract string[] getEnabledCipherSuites();

    /// Sets the cipher suites enabled for use on this engine. <P> Each cipher suite in the `suites` parameter must have
    /// been listed by getSupportedCipherSuites(), or the method will fail. Following a successful call to this method,
    /// only suites listed in the `suites` parameter are enabled for use. <P> Note that the standard list of cipher
    /// suite names may be found in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#jsse-cipher-suite-names"> JSSE Cipher Suite Names</a> section
    /// of the Java Security Standard Algorithm Names Specification. Providers may support cipher suite names not found
    /// in this list or might not use the recommended name for a certain cipher suite. <P> See
    /// `getEnabledCipherSuites()` for more information on why a specific cipher suite may never be used on an engine.
    abstract void setEnabledCipherSuites(string[] suites);

    /// Returns the names of the protocols which could be enabled for use with this `SSLEngine`.
    abstract string[] getSupportedProtocols();

    /// Returns the names of the protocol versions which are currently enabled for use with this `SSLEngine`. <P> Note
    /// that even if a protocol is enabled, it may never be used. This can occur if the peer does not support the
    /// protocol, or its use is restricted, or there are no enabled cipher suites supported by the protocol.
    abstract string[] getEnabledProtocols();

    /// Set the protocol versions enabled for use on this engine. <P> The protocols must have been listed by
    /// getSupportedProtocols() as being supported. Following a successful call to this method, only protocols listed in
    /// the `protocols` parameter are enabled for use.
    abstract void setEnabledProtocols(string[] protocols);

    /// Returns the `SSLSession` in use in this `SSLEngine`. <P> These can be long-lived, and frequently correspond to
    /// an entire login session for some user. The session specifies a particular cipher suite which is being actively
    /// used by all connections in that session, as well as the identities of the session's client and server. <P>
    /// Unlike `SSLSocket.getSession()` this method does not block until handshaking is complete. <P> Until the initial
    /// handshake has completed, this method returns a session object which reports an invalid cipher suite of
    /// "SSL_NULL_WITH_NULL_NULL".
    abstract SSLSession getSession();

    /// Returns the `SSLSession` being constructed during a SSL/TLS/DTLS handshake. TLS/DTLS protocols may negotiate
    /// parameters that are needed when using an instance of this class, but before the `SSLSession` has been completely
    /// initialized and made available via `getSession`. For example, the list of valid signature algorithms may
    /// restrict the type of certificates that can be used during TrustManager decisions, or the maximum TLS/DTLS
    /// fragment packet sizes can be resized to better support the network environment. This method provides early
    /// access to the `SSLSession` being constructed. Depending on how far the handshake has progressed, some data may
    /// not yet be available for use. For example, if a remote server will be sending a Certificate chain, but that
    /// chain has yet not been processed, the `getPeerCertificates` method of `SSLSession` will throw a
    /// SSLPeerUnverifiedException. Once that chain has been processed, `getPeerCertificates` will return the proper
    /// value.
    SSLSession getHandshakeSession()
    {
        // port:translated javax.net.ssl.SSLEngine#getHandshakeSession(): B11
        throw new UnsupportedOperationException();
    }

    /// Initiates handshaking (initial or renegotiation) on this SSLEngine. <P> This method is not needed for the
    /// initial handshake, as the `wrap()` and `unwrap()` methods will implicitly call this method if handshaking has
    /// not already begun. <P> Note that the peer may also request a session renegotiation with this `SSLEngine` by
    /// sending the appropriate session renegotiate handshake message. <P> Unlike the `SSLSocket#startHandshake()`
    /// method, this method does not block until handshaking is completed. <P> To force a complete SSL/TLS/DTLS session
    /// renegotiation, the current session should be invalidated prior to calling this method. <P> Some protocols may
    /// not support multiple handshakes on an existing engine and may throw an `SSLException`.
    abstract void beginHandshake();

    /// Configures the engine to use client (or server) mode when handshaking. <P> This method must be called before any
    /// handshaking occurs. Once handshaking has begun, the mode can not be reset for the life of this engine. <P>
    /// Servers normally authenticate themselves, and clients are not required to do so.
    abstract void setUseClientMode(bool mode);

    /// Returns true if the engine is set to use client mode when handshaking.
    abstract bool getUseClientMode();

    /// Configures the engine to require client authentication. This option is only useful for engines in the server
    /// mode. <P> An engine's client authentication setting is one of the following: client authentication required
    /// client authentication requested no client authentication desired <P> Unlike `setWantClientAuth(boolean)`, if
    /// this option is set and the client chooses not to provide authentication information about itself, the
    /// negotiations will stop and the engine will begin its closure procedure. <P> Calling this method overrides any
    /// previous setting made by this method or `setWantClientAuth(boolean)`.
    abstract void setNeedClientAuth(bool need);

    /// Returns true if the engine will require client authentication. This option is only useful to engines in the
    /// server mode.
    abstract bool getNeedClientAuth();

    /// Configures the engine to request client authentication. This option is only useful for engines in the server
    /// mode. <P> An engine's client authentication setting is one of the following: client authentication required
    /// client authentication requested no client authentication desired <P> Unlike `setNeedClientAuth(boolean)`, if
    /// this option is set and the client chooses not to provide authentication information about itself, the
    /// negotiations will continue. <P> Calling this method overrides any previous setting made by this method or
    /// `setNeedClientAuth(boolean)`.
    abstract void setWantClientAuth(bool want);

    /// Returns true if the engine will request client authentication. This option is only useful for engines in the
    /// server mode.
    abstract bool getWantClientAuth();

    /// Controls whether new SSL sessions may be established by this engine. If session creations are not allowed, and
    /// there are no existing sessions to resume, there will be no successful handshaking.
    abstract void setEnableSessionCreation(bool flag);

    /// Returns true if new SSL sessions may be established by this engine.
    abstract bool getEnableSessionCreation();

    /// Returns the most recent application protocol value negotiated for this connection. If supported by the
    /// underlying SSL/TLS/DTLS implementation, application name negotiation mechanisms such as <a
    /// href="http://www.ietf.org/rfc/rfc7301.txt"> RFC 7301 </a>, the Application-Layer Protocol Negotiation (ALPN),
    /// can negotiate application-level values between peers.
    string getApplicationProtocol()
    {
        // port:translated javax.net.ssl.SSLEngine#getApplicationProtocol(): B11
        throw new UnsupportedOperationException();
    }

    /// Returns the application protocol value negotiated on a SSL/TLS handshake currently in progress. Like
    /// `getHandshakeSession()`, a connection may be in the middle of a handshake. The application protocol may or may
    /// not yet be available.
    string getHandshakeApplicationProtocol()
    {
        // port:translated javax.net.ssl.SSLEngine#getHandshakeApplicationProtocol(): B11
        throw new UnsupportedOperationException();
    }

    /// Registers a callback function that selects an application protocol value for a SSL/TLS/DTLS handshake. The
    /// function overrides any values supplied using `SSLParameters.setApplicationProtocols` and it supports the
    /// following type parameters: <blockquote> <dl> <dt> `SSLEngine` <dd> The function's first argument allows the
    /// current `SSLEngine` to be inspected, including the handshake session and configuration settings. <dt>
    /// `List<String>` <dd> The function's second argument lists the application protocol names advertised by the TLS
    /// peer. <dt> `String` <dd> The function's result is an application protocol name, or null to indicate that none of
    /// the advertised names are acceptable. If the return value is an empty `String` then application protocol
    /// indications will not be used. If the return value is null (no value chosen) or is a value that was not
    /// advertised by the peer, the underlying protocol will determine what action to take. (For example, ALPN will send
    /// a "no_application_protocol" alert and terminate the connection.) </dl> </blockquote> For example, the following
    /// call registers a callback function that examines the TLS handshake parameters and selects an application
    /// protocol name: `serverEngine.setHandshakeApplicationProtocolSelector( (serverEngine, clientProtocols) -> {
    /// SSLSession session = serverEngine.getHandshakeSession(); return chooseApplicationProtocol( serverEngine,
    /// clientProtocols, session.getProtocol(), session.getCipherSuite());`); }
    void setHandshakeApplicationProtocolSelector(BiFunction!(SSLEngine, List!(string), string) selector)
    {
        // port:translated javax.net.ssl.SSLEngine#setHandshakeApplicationProtocolSelector(BiFunction): B11
        throw new UnsupportedOperationException();
    }

    /// Retrieves the callback function that selects an application protocol value during a SSL/TLS/DTLS handshake. See
    /// `setHandshakeApplicationProtocolSelector` for the function's type parameters.
    BiFunction!(SSLEngine, List!(string), string) getHandshakeApplicationProtocolSelector()
    {
        // port:translated javax.net.ssl.SSLEngine#getHandshakeApplicationProtocolSelector(): B11
        throw new UnsupportedOperationException();
    }

    // port:pending javax.net.ssl.SSLEngine#getHandshakeStatus(): type javax.net.ssl.SSLEngineResult.HandshakeStatus is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#getSSLParameters(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLEngine#setSSLParameters(SSLParameters): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLEngine#unwrap(ByteBuffer,ByteBuffer): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#unwrap(ByteBuffer,ByteBuffer[]): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#unwrap(ByteBuffer,ByteBuffer[],int,int): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#wrap(ByteBuffer,ByteBuffer): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#wrap(ByteBuffer[],ByteBuffer): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLEngine#wrap(ByteBuffer[],int,int,ByteBuffer): type javax.net.ssl.SSLEngineResult is not mapped to a D symbol
}

@("port:oracle javax.net.ssl.SSLEngine#getApplicationProtocol()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SSLEngine)];
    storage[] = __traits(initSymbol, SSLEngine)[];
    auto self = cast(SSLEngine) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.SSLEngine.getApplicationProtocol())));
}

@("port:oracle javax.net.ssl.SSLEngine#getHandshakeApplicationProtocol()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SSLEngine)];
    storage[] = __traits(initSymbol, SSLEngine)[];
    auto self = cast(SSLEngine) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.SSLEngine.getHandshakeApplicationProtocol())));
}

@("port:oracle javax.net.ssl.SSLEngine#getHandshakeApplicationProtocolSelector()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SSLEngine)];
    storage[] = __traits(initSymbol, SSLEngine)[];
    auto self = cast(SSLEngine) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.SSLEngine.getHandshakeApplicationProtocolSelector());
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle javax.net.ssl.SSLEngine#getHandshakeSession()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SSLEngine)];
    storage[] = __traits(initSymbol, SSLEngine)[];
    auto self = cast(SSLEngine) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.SSLEngine.getHandshakeSession())));
}

@("port:oracle javax.net.ssl.SSLEngine#setHandshakeApplicationProtocolSelector(BiFunction)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SSLEngine)];
    storage[] = __traits(initSymbol, SSLEngine)[];
    auto self = cast(SSLEngine) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.SSLEngine.setHandshakeApplicationProtocolSelector(
                cast(BiFunction!(SSLEngine, List!(string), string)) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException(self.SSLEngine.setHandshakeApplicationProtocolSelector(BiFunction!(SSLEngine,
                List!(string), string).of((SSLEngine a, List!(string) b) => "a")));
        assert(threw!UnsupportedOperationException(thrown));
    }
}
// port:end
