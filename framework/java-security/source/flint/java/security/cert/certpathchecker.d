/*
 * Copyright (c) 2012, Oracle and/or its affiliates. All rights reserved.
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
// CertPathChecker.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathChecker`.
module flint.java.security.cert.certpathchecker;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathChecker sha256:61df7bbfbe394e833e213dab4ef638cce8cc9208b0e6daf5617c29f96c6ae3e6
/// Performs one or more checks on each `Certificate` of a `CertPath`. A `CertPathChecker` implementation is typically
/// created to extend a certification path validation algorithm. For example, an implementation may check for and
/// process a critical private extension of each certificate in a certification path.
interface CertPathChecker
{
    /// Initializes the internal state of this `CertPathChecker`. The `forward` flag specifies the order that
    /// certificates will be passed to the `check` method (forward or reverse).
    void init(bool forward);

    /// Indicates if forward checking is supported. Forward checking refers to the ability of the `CertPathChecker` to
    /// perform its checks when certificates are presented to the `check` method in the forward direction (from target
    /// to trust anchor).
    bool isForwardCheckingSupported();

    // port:pending java.security.cert.CertPathChecker#check(Certificate): type java.security.cert.Certificate is not mapped to a D symbol
}
// port:end
