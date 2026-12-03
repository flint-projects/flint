/*
 * Copyright (c) 1999, 2020, Oracle and/or its affiliates. All rights reserved.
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
// SSLContextSpi.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLContextSpi`.
module flint.javax.net.ssl.sslcontextspi;

import flint.javax.net.ssl.keymanager : KeyManager;
import flint.javax.net.ssl.sslengine : SSLEngine;
import flint.javax.net.ssl.sslsessioncontext : SSLSessionContext;
import flint.java.security.securerandom : SecureRandom;
import flint.javax.net.ssl.trustmanager : TrustManager;
import flint.javax.net.ssl.sslparameters : SSLParameters;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLContextSpi sha256:6c06e5f322a669175e8e45bb7aee35e6cb1f59221c3073d09758635d03c169cf
/// This class defines the Service Provider Interface (SPI) for the `SSLContext` class. All the abstract methods in this
/// class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// particular SSL context.
abstract class SSLContextSpi
{
    /// Initializes this context.
    protected abstract void engineInit(KeyManager[] km, TrustManager[] tm, SecureRandom sr);

    /// Creates a new `SSLEngine` using this context. <P> Applications using this factory method are providing no hints
    /// for an internal session reuse strategy. If hints are desired, `int)` should be used instead. <P> Some cipher
    /// suites (such as Kerberos) require remote hostname information, in which case this factory method should not be
    /// used.
    protected abstract SSLEngine engineCreateSSLEngine();

    /// Creates a `SSLEngine` using this context. <P> Applications using this factory method are providing hints for an
    /// internal session reuse strategy. <P> Some cipher suites (such as Kerberos) require remote hostname information,
    /// in which case peerHost needs to be specified.
    protected abstract SSLEngine engineCreateSSLEngine(string host, int port);

    /// Returns a server `SSLSessionContext` object for this context.
    protected abstract SSLSessionContext engineGetServerSessionContext();

    /// Returns a client `SSLSessionContext` object for this context.
    protected abstract SSLSessionContext engineGetClientSessionContext();

    /// Returns a copy of the SSLParameters indicating the default settings for this SSL context. The parameters will
    /// always have the ciphersuite and protocols arrays set to non-null values. The default implementation obtains the
    /// parameters from an SSLSocket created by calling the `SocketFactory.createSocket()` method of this context's
    /// SocketFactory.
    protected SSLParameters engineGetDefaultSSLParameters()
    {
        // port:body javax.net.ssl.SSLContextSpi#engineGetDefaultSSLParameters()
        assert(0, "port:body javax.net.ssl.SSLContextSpi#engineGetDefaultSSLParameters()");
        // port:end-body
    }

    /// Returns a copy of the SSLParameters indicating the maximum supported settings for this SSL context. The
    /// parameters will always have the ciphersuite and protocols arrays set to non-null values. The default
    /// implementation obtains the parameters from an SSLSocket created by calling the `SocketFactory.createSocket()`
    /// method of this context's SocketFactory.
    protected SSLParameters engineGetSupportedSSLParameters()
    {
        // port:body javax.net.ssl.SSLContextSpi#engineGetSupportedSSLParameters()
        assert(0, "port:body javax.net.ssl.SSLContextSpi#engineGetSupportedSSLParameters()");
        // port:end-body
    }

    // port:pending javax.net.ssl.SSLContextSpi#engineGetServerSocketFactory(): type javax.net.ssl.SSLServerSocketFactory is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLContextSpi#engineGetSocketFactory(): type javax.net.ssl.SSLSocketFactory is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLContextSpi#getDefaultSocket(): type javax.net.ssl.SSLSocket is not mapped to a D symbol
}
// port:end
