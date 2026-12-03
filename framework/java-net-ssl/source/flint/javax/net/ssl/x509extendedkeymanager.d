/*
 * Copyright (c) 2004, 2018, Oracle and/or its affiliates. All rights reserved.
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
// X509ExtendedKeyManager.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.X509ExtendedKeyManager`.
module flint.javax.net.ssl.x509extendedkeymanager;

import flint.javax.net.ssl.x509keymanager : X509KeyManager;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.X509ExtendedKeyManager sha256:93df676fbb645a08b2ea9a21be3f254fd2cf61df25a040a0ddac7556a4642578
/// Abstract class that provides for extension of the X509KeyManager interface. <P> Methods in this class should be
/// overridden to provide actual implementations.
abstract class X509ExtendedKeyManager : X509KeyManager
{
    /// Constructor used by subclasses only.
    protected this()
    {
    }

    // port:pending javax.net.ssl.X509ExtendedKeyManager#chooseEngineClientAlias(String[],Principal[],SSLEngine): type java.security.Principal is not mapped to a D symbol

    // port:pending javax.net.ssl.X509ExtendedKeyManager#chooseEngineServerAlias(String,Principal[],SSLEngine): type java.security.Principal is not mapped to a D symbol
}
// port:end
