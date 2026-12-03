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
// X509TrustManager.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.X509TrustManager`.
module flint.javax.net.ssl.x509trustmanager;

import flint.javax.net.ssl.trustmanager : TrustManager;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.X509TrustManager sha256:1e534535a888868bc6f4c5411c7eadaedbe6f35b6fc6c8d0b7d764167e8de5bb
/// Instance of this interface manage which X509 certificates may be used to authenticate the remote side of a secure
/// socket. Decisions may be based on trusted certificate authorities, certificate revocation lists, online status
/// checking or other means.
interface X509TrustManager : TrustManager
{
    // port:pending javax.net.ssl.X509TrustManager#checkClientTrusted(X509Certificate[],String): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509TrustManager#checkServerTrusted(X509Certificate[],String): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509TrustManager#getAcceptedIssuers(): type java.security.cert.X509Certificate is not mapped to a D symbol
}
// port:end
