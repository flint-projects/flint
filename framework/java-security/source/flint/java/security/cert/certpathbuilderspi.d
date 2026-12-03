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
// CertPathBuilderSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathBuilderSpi`.
module flint.java.security.cert.certpathbuilderspi;

import flint.java.security.cert.certpathchecker : CertPathChecker;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathBuilderSpi sha256:359b9f5a9dc4e296da3c5a2cfb9b20fa04e45bbef7751cd6d90ca77e06e236a3
/// The Service Provider Interface (SPI) for the `CertPathBuilder` class. All `CertPathBuilder` implementations must
/// include a class (the SPI class) that extends this class (`CertPathBuilderSpi`) and implements all of its methods. In
/// general, instances of this class should only be accessed through the `CertPathBuilder` class. For details, see the
/// Java Cryptography Architecture. Concurrent Access Instances of this class need not be protected against concurrent
/// access from multiple threads. Threads that need to access a single `CertPathBuilderSpi` instance concurrently should
/// synchronize amongst themselves and provide the necessary locking before calling the wrapping `CertPathBuilder`
/// object. However, implementations of `CertPathBuilderSpi` may still encounter concurrency issues, since multiple
/// threads each manipulating a different `CertPathBuilderSpi` instance need not synchronize.
abstract class CertPathBuilderSpi
{
    /// Returns a `CertPathChecker` that this implementation uses to check the revocation status of certificates. A PKIX
    /// implementation returns objects of type `PKIXRevocationChecker`. The primary purpose of this method is to allow
    /// callers to specify additional input parameters and options specific to revocation checking. See the class
    /// description of `CertPathBuilder` for an example. This method was added to version 1.8 of the Java Platform
    /// Standard Edition. In order to maintain backwards compatibility with existing service providers, this method
    /// cannot be abstract and by default throws an `UnsupportedOperationException`.
    CertPathChecker engineGetRevocationChecker()
    {
        // port:translated java.security.cert.CertPathBuilderSpi#engineGetRevocationChecker(): B11
        throw new UnsupportedOperationException();
    }

    // port:pending java.security.cert.CertPathBuilderSpi#engineBuild(CertPathParameters): type java.security.cert.CertPathBuilderResult is not mapped to a D symbol
}
// port:end
