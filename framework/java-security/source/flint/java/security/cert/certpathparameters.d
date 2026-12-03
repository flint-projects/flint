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
// CertPathParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathParameters`.
module flint.java.security.cert.certpathparameters;

import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathParameters sha256:85b77275d751d6846a7a103ba067699c62f08cd98fb1f6c98c7c95cc9a4cbedd
/// A specification of certification path algorithm parameters. The purpose of this interface is to group (and provide
/// type safety for) all `CertPath` parameter specifications. All `CertPath` parameter specifications must implement
/// this interface.
interface CertPathParameters
{
    /// Makes a copy of this `CertPathParameters`. Changes to the copy will not affect the original and vice versa.
    Any clone();
}
// port:end
