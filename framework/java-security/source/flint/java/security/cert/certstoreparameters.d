/*
 * Copyright (c) 2000, 2013, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// CertStoreParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertStoreParameters`.
module flint.java.security.cert.certstoreparameters;

import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertStoreParameters sha256:f7e168d870363d12c2fc8cd42c5bf99cf04f01d8b31a7a8edebd6873762ce8a9
/// A specification of `CertStore` parameters. The purpose of this interface is to group (and provide type safety for)
/// all `CertStore` parameter specifications. All `CertStore` parameter specifications must implement this interface.
/// Typically, a `CertStoreParameters` object is passed as a parameter to one of the `CertStore.getInstance` methods.
/// The `getInstance` method returns a `CertStore` that is used for retrieving `Certificate`s and `CRL`s. The
/// `CertStore` that is returned is initialized with the specified parameters. The type of parameters needed may vary
/// between different types of `CertStore`s.
interface CertStoreParameters
{
    /// Makes a copy of this `CertStoreParameters`. The precise meaning of "copy" may depend on the class of the
    /// `CertStoreParameters` object. A typical implementation performs a "deep copy" of this object, but this is not an
    /// absolute requirement. Some implementations may perform a "shallow copy" of some or all of the fields of this
    /// object. Note that the `CertStore.getInstance` methods make a copy of the specified `CertStoreParameters`. A deep
    /// copy implementation of `clone` is safer and more robust, as it prevents the caller from corrupting a shared
    /// `CertStore` by subsequently modifying the contents of its initialization parameters. However, a shallow copy
    /// implementation of `clone` is more appropriate for applications that need to hold a reference to a parameter
    /// contained in the `CertStoreParameters`. For example, a shallow copy clone allows an application to release the
    /// resources of a particular `CertStore` initialization parameter immediately, rather than waiting for the garbage
    /// collection mechanism. This should be done with the utmost care, since the `CertStore` may still be in use by
    /// other threads. Each subclass should state the precise behavior of this method so that users and developers know
    /// what to expect.
    Any clone();
}
// port:end
