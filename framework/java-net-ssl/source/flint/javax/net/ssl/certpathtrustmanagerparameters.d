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

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.CertPathTrustManagerParameters sha256:d66b5535b1cce5e5eaa83a071aa77871956738926bceae0355fac10b93ac45c4
/// A wrapper for CertPathParameters. This class is used to pass validation settings to CertPath based `TrustManager`s
/// using the `TrustManagerFactory.init()` method. Instances of this class are immutable.
class CertPathTrustManagerParameters : ManagerFactoryParameters
{
    private CertPathParameters parameters;

    @disable this();

    // port:pending javax.net.ssl.CertPathTrustManagerParameters#<init>(CertPathParameters): the body is not written yet (--strip-pending)

    // port:pending javax.net.ssl.CertPathTrustManagerParameters#getParameters(): the body is not written yet (--strip-pending)
}
// port:end
