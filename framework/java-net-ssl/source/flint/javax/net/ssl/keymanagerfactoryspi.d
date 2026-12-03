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
// KeyManagerFactorySpi.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.KeyManagerFactorySpi`.
module flint.javax.net.ssl.keymanagerfactoryspi;

import flint.javax.net.ssl.keymanager : KeyManager;
import flint.javax.net.ssl.managerfactoryparameters : ManagerFactoryParameters;
import flint.java.security.keystore : KeyStore;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.KeyManagerFactorySpi sha256:18262b271bf266af8ffea084a2077eb9f630356134a0a967c28ca20a0c851013
/// This class defines the Service Provider Interface (SPI) for the KeyManagerFactory class. All the abstract methods in
/// this class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// particular key manager factory.
abstract class KeyManagerFactorySpi
{
    /// Initializes this factory with a source of key material.
    protected abstract void engineInit(KeyStore ks, wchar[] password);

    /// Initializes this factory with a source of key material. <P> In some cases, initialization parameters other than
    /// a keystore and password may be needed by a provider. Users of that particular provider are expected to pass an
    /// implementation of the appropriate <CODE>ManagerFactoryParameters</CODE> as defined by the provider. The provider
    /// can then call the specified methods in the ManagerFactoryParameters implementation to obtain the needed
    /// information.
    protected abstract void engineInit(ManagerFactoryParameters spec);

    /// Returns one key manager for each type of key material.
    protected abstract KeyManager[] engineGetKeyManagers();
}
// port:end
