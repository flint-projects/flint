/*
 * Copyright (c) 2010, 2021, Oracle and/or its affiliates. All rights reserved.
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
// X509ExtendedTrustManager.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.X509ExtendedTrustManager`.
module flint.javax.net.ssl.x509extendedtrustmanager;

import flint.javax.net.ssl.x509trustmanager : X509TrustManager;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.X509ExtendedTrustManager sha256:9850bbe1520b0f52587e6fd9d4dd8b0d5b8339effc85013ffbd2b2756d6a2f40
/// Extensions to the `X509TrustManager` interface to support SSL/TLS/DTLS connection sensitive trust management. To
/// prevent man-in-the-middle attacks, hostname checks can be done to verify that the hostname in an end-entity
/// certificate matches the targeted hostname. TLS/DTLS does not require such checks, but some protocols over TLS/DTLS
/// (such as HTTPS) do. In earlier versions of the JDK, the certificate chain checks were done at the SSL/TLS/DTLS
/// layer, and the hostname verification checks were done at the layer over TLS/DTLS. This class allows for the checking
/// to be done during a single call to this class. RFC 2830 defines the server identification specification for the
/// "LDAPS" algorithm. RFC 2818 defines both the server identification and the client identification specification for
/// the "HTTPS" algorithm.
abstract class X509ExtendedTrustManager : X509TrustManager
{
    // port:pending javax.net.ssl.X509ExtendedTrustManager#checkClientTrusted(X509Certificate[],String,SSLEngine): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509ExtendedTrustManager#checkClientTrusted(X509Certificate[],String,Socket): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509ExtendedTrustManager#checkServerTrusted(X509Certificate[],String,SSLEngine): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509ExtendedTrustManager#checkServerTrusted(X509Certificate[],String,Socket): type java.security.cert.X509Certificate is not mapped to a D symbol
}
// port:end
