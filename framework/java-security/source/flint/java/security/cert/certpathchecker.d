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

import flint.java.security.cert.certificate : Certificate;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathChecker sha256:95faaf8916dfaac96588ecc287551b4f9ed778a5d0fa9b12c74371c4bfcb57ff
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

    /// Performs the check(s) on the specified certificate using its internal state. The certificates are presented in
    /// the order specified by the `init` method.
    void check(Certificate cert);
}
// port:end
