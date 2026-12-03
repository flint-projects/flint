/*
 * Copyright (c) 1997, 2019, Oracle and/or its affiliates. All rights reserved.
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
// CertificateNotYetValidException.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertificateNotYetValidException`.
module flint.java.security.cert.certificatenotyetvalidexception;

import flint.java.security.cert.certificateexception : CertificateException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertificateNotYetValidException sha256:27ba4ed5dd710cc0ce1c3b49620ecef4119f1e823b950e53fe5b389dc6bf0e44
/// Certificate is not yet valid exception. This is thrown whenever the current `Date` or the specified `Date` is before
/// the `notBefore` date/time in the Certificate validity period.
class CertificateNotYetValidException : CertificateException
{
    /// Constructs a CertificateNotYetValidException with no detail message. A detail message is a String that describes
    /// this particular exception.
    this()
    {
        super();
    }

    /// Constructs a CertificateNotYetValidException with the specified detail message. A detail message is a String
    /// that describes this particular exception.
    this(string message)
    {
        super(message);
    }
}
// port:end
