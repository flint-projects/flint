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
// X509KeyManager.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.X509KeyManager`.
module flint.javax.net.ssl.x509keymanager;

import flint.javax.net.ssl.keymanager : KeyManager;
import flint.java.security.privatekey : PrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.X509KeyManager sha256:79f9ecfae4a7233d07e46c334fb696def4f7009b17c900d5fb189da5851cca88
/// Instances of this interface manage which X509 certificate-based key pairs are used to authenticate the local side of
/// a secure socket. <P> During secure socket negotiations, implementations call methods in this interface to: <UL> <LI>
/// determine the set of aliases that are available for negotiations based on the criteria presented, <LI> select the
/// best alias based on the criteria presented, and <LI> obtain the corresponding key material for given aliases. </UL>
/// <P> Note: the X509ExtendedKeyManager should be used in favor of this class.
interface X509KeyManager : KeyManager
{
    /// Returns the key associated with the given alias.
    PrivateKey getPrivateKey(string alias_);

    // port:pending javax.net.ssl.X509KeyManager#chooseClientAlias(String[],Principal[],Socket): type java.security.Principal is not mapped to a D symbol

    // port:pending javax.net.ssl.X509KeyManager#chooseServerAlias(String,Principal[],Socket): type java.security.Principal is not mapped to a D symbol

    // port:pending javax.net.ssl.X509KeyManager#getCertificateChain(String): type java.security.cert.X509Certificate is not mapped to a D symbol

    // port:pending javax.net.ssl.X509KeyManager#getClientAliases(String,Principal[]): type java.security.Principal is not mapped to a D symbol

    // port:pending javax.net.ssl.X509KeyManager#getServerAliases(String,Principal[]): type java.security.Principal is not mapped to a D symbol
}
// port:end
