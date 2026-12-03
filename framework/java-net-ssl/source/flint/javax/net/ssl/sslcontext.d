/*
 * Copyright (c) 1999, 2022, Oracle and/or its affiliates. All rights reserved.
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
// SSLContext.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLContext`.
module flint.javax.net.ssl.sslcontext;

import flint.javax.net.ssl.keymanager : KeyManager;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.provider : Provider;
import flint.javax.net.ssl.sslcontextspi : SSLContextSpi;
import flint.javax.net.ssl.sslengine : SSLEngine;
import flint.javax.net.ssl.sslparameters : SSLParameters;
import flint.javax.net.ssl.sslsessioncontext : SSLSessionContext;
import flint.java.security.securerandom : SecureRandom;
import flint.javax.net.ssl.trustmanager : TrustManager;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLContext sha256:6a1f20dab9e9be52460b462fde77f3fa5556105f07c671aba3be4c6fcb94b51f
/// Instances of this class represent a secure socket protocol implementation which acts as a factory for secure socket
/// factories or `SSLEngine`s. This class is initialized with an optional set of key and trust managers and source of
/// secure random bytes. Every implementation of the Java platform is required to support the following standard
/// `SSLContext` protocol: `TLSv1.2` This protocol is described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#sslcontext-algorithms"> SSLContext section</a> of the Java
/// Security Standard Algorithm Names Specification. Consult the release documentation for your implementation to see if
/// any other protocols are supported.
class SSLContext
{
    private Provider provider;
    private SSLContextSpi contextSpi;
    private string protocol;

    @disable this();

    /// Returns a `SSLContext` object that implements the specified secure socket protocol. This method traverses the
    /// list of registered security Providers, starting with the most preferred Provider. A new SSLContext object
    /// encapsulating the SSLContextSpi implementation from the first Provider that supports the specified protocol is
    /// returned. Note that the list of registered providers may be retrieved via the `Security.getProviders()` method.
    static SSLContext getInstance(string protocol)
    {
        // port:body javax.net.ssl.SSLContext#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (protocol is null)
            throw new NullPointerException("null protocol name");
        // The pinned OpenSSL backs no SSLContext service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.sslContext, protocol);
        throw new NoSuchAlgorithmException(protocol ~ " SSLContext not available");
        // port:end-body
    }

    /// Returns a `SSLContext` object that implements the specified secure socket protocol. A new SSLContext object
    /// encapsulating the SSLContextSpi implementation from the specified provider is returned. The specified provider
    /// must be registered in the security provider list. Note that the list of registered providers may be retrieved
    /// via the `Security.getProviders()` method.
    static SSLContext getInstance(string protocol, string provider)
    {
        // port:body javax.net.ssl.SSLContext#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (protocol is null)
            throw new NullPointerException("null protocol name");
        // The pinned OpenSSL backs no SSLContext service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.sslContext, protocol, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ protocol ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns a `SSLContext` object that implements the specified secure socket protocol. A new SSLContext object
    /// encapsulating the SSLContextSpi implementation from the specified Provider object is returned. Note that the
    /// specified Provider object does not have to be registered in the provider list.
    static SSLContext getInstance(string protocol, Provider provider)
    {
        // port:body javax.net.ssl.SSLContext#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (protocol is null)
            throw new NullPointerException("null protocol name");
        // The pinned OpenSSL backs no SSLContext service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.sslContext, protocol, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ protocol ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the protocol name of this `SSLContext` object. This is the same name that was specified in one of the
    /// `getInstance` calls that created this `SSLContext` object.
    final string getProtocol() const pure nothrow @nogc
    {
        return this.protocol;
    }

    /// Returns the provider of this `SSLContext` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the server session context, which represents the set of SSL sessions available for use during the
    /// handshake phase of server-side SSL sockets. <P> This context may be unavailable in some environments, in which
    /// case this method returns null. For example, when the underlying SSL provider does not provide an implementation
    /// of SSLSessionContext interface, this method returns null. A non-null session context is returned otherwise.
    final SSLSessionContext getServerSessionContext()
    {
        // port:translated javax.net.ssl.SSLContext#getServerSessionContext(): B1 B3 B12 B22
        if (contextSpi is null)
            throwNullPointerException();
        return SSLContextSpiAccess.engineGetServerSessionContext(contextSpi);
    }

    /// Returns the client session context, which represents the set of SSL sessions available for use during the
    /// handshake phase of client-side SSL sockets. <P> This context may be unavailable in some environments, in which
    /// case this method returns null. For example, when the underlying SSL provider does not provide an implementation
    /// of SSLSessionContext interface, this method returns null. A non-null session context is returned otherwise.
    final SSLSessionContext getClientSessionContext()
    {
        // port:translated javax.net.ssl.SSLContext#getClientSessionContext(): B1 B3 B12 B22
        if (contextSpi is null)
            throwNullPointerException();
        return SSLContextSpiAccess.engineGetClientSessionContext(contextSpi);
    }

    // port:pending javax.net.ssl.SSLContext#<init>(SSLContextSpi,Provider,String): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#VH_DEFAULT_CONTEXT: a constant whose initializer is not a literal

    // port:pending javax.net.ssl.SSLContext#createSSLEngine(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#createSSLEngine(String,int): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#defaultContext: mutable static state

    // port:pending javax.net.ssl.SSLContext#getDefault(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#getDefaultSSLParameters(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#getServerSocketFactory(): type javax.net.ssl.SSLServerSocketFactory is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLContext#getSocketFactory(): type javax.net.ssl.SSLSocketFactory is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLContext#getSupportedSSLParameters(): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#init(KeyManager[],TrustManager[],SecureRandom): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.SSLContext#setDefault(SSLContext): the body is not written yet (--strip-pending)
}

/// R28: Java's same-package access to `SSLContextSpi`'s protected members, which D's protected doesn't give this module.
private abstract class SSLContextSpiAccess : SSLContextSpi
{
    @disable this();

    static SSLSessionContext engineGetClientSessionContext(SSLContextSpi target)
    {
        return target.engineGetClientSessionContext();
    }

    static SSLSessionContext engineGetServerSessionContext(SSLContextSpi target)
    {
        return target.engineGetServerSessionContext();
    }
}

@("port:oracle javax.net.ssl.SSLContext#getInstance(String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(SSLContext.getInstance(""))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("a"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("abc"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("ABC"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("a-b"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("rwx"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("rw-r--r--"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("0"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("123"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("-1"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance(" "))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("\u00E9t\u00E9"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("\U0001F600"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("null protocol name"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(SSLContext.getInstance("SSLContext"))) is typeid(NoSuchAlgorithmException));
}

@("port:oracle javax.net.ssl.SSLContext#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(SSLContext.getInstance("", cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("a", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("abc",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("ABC",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("a-b",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("rwx",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("rw-r--r--",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("0", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("123",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("-1", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance(" ", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("\u00E9t\u00E9",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("\U0001F600",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("null protocol name",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("SSLContext",
            cast(Provider) null))) is typeid(IllegalArgumentException));
}

@("port:oracle javax.net.ssl.SSLContext#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(SSLContext.getInstance("", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("a", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("abc", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("ABC", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a-b", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rwx", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rw-r--r--", "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("0", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("123", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("-1", "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance(" ", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\u00E9t\u00E9",
            "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\U0001F600",
            "\U0001F600"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("null protocol name",
            "null protocol name"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("SSLContext",
            "SSLContext"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("SSLContext", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("-1", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rw-r--r--", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("-1", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\U0001F600", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("abc", "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rwx", "SSLContext"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("abc", "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rwx", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a-b", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("", "\U0001F600"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("abc", "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("123", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance(" ", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("ABC", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\u00E9t\u00E9", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("0", "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a-b", "SSLContext"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD", "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("a-b", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("-1", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("\uFFFD", "SSLContext"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("abc", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(SSLContext.getInstance("0", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("\U0001F600", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(SSLContext.getInstance("rw-r--r--", "0"))) is typeid(NoSuchProviderException));
}
// port:end
