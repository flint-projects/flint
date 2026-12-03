/*
 * Copyright (c) 2003, Oracle and/or its affiliates. All rights reserved.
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
// CertPathTrustManagerParameters.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.CertPathTrustManagerParameters`.
module flint.javax.net.ssl.certpathtrustmanagerparameters;

import flint.java.security.cert.certpathparameters : CertPathParameters;
import flint.javax.net.ssl.managerfactoryparameters : ManagerFactoryParameters;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.CertPathTrustManagerParameters sha256:9a9038293606db33830bceafa95f40e64eba22c0c923b1d966be2cecb68d83aa
/// A wrapper for CertPathParameters. This class is used to pass validation settings to CertPath based `TrustManager`s
/// using the `TrustManagerFactory.init()` method. Instances of this class are immutable.
class CertPathTrustManagerParameters : ManagerFactoryParameters
{
    private CertPathParameters parameters;

    /// Construct new CertPathTrustManagerParameters from the specified parameters. The parameters are cloned to protect
    /// against subsequent modification.
    this(CertPathParameters parameters)
    {
        // port:body javax.net.ssl.CertPathTrustManagerParameters#<init>(CertPathParameters)
        assert(0, "port:body javax.net.ssl.CertPathTrustManagerParameters#<init>(CertPathParameters)");
        // port:end-body
    }

    /// Return a clone of the CertPathParameters encapsulated by this class.
    CertPathParameters getParameters()
    {
        // port:body javax.net.ssl.CertPathTrustManagerParameters#getParameters()
        assert(0, "port:body javax.net.ssl.CertPathTrustManagerParameters#getParameters()");
        // port:end-body
    }
}
// port:end
