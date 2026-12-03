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
// CertPathBuilderResult.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathBuilderResult`.
module flint.java.security.cert.certpathbuilderresult;

import flint.java.security.cert.certpath : CertPath;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathBuilderResult sha256:fbce59b0ffdf60706b582198d5c17f6ae383bac99f9b194e930197cbe191e55d
/// A specification of the result of a certification path builder algorithm. All results returned by the
/// `CertPathBuilder.build` method must implement this interface. At a minimum, a `CertPathBuilderResult` contains the
/// `CertPath` built by the `CertPathBuilder` instance. Implementations of this interface may add methods to return
/// implementation or algorithm specific information, such as debugging information or certification path validation
/// results. Concurrent Access Unless otherwise specified, the methods defined in this interface are not thread-safe.
/// Multiple threads that need to access a single object concurrently should synchronize amongst themselves and provide
/// the necessary locking. Multiple threads each manipulating separate objects need not synchronize.
interface CertPathBuilderResult
{
    /// Returns the built certification path.
    CertPath getCertPath();

    /// Makes a copy of this `CertPathBuilderResult`. Changes to the copy will not affect the original and vice versa.
    Any clone();
}
// port:end
