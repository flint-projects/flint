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
// CertStoreSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertStoreSpi`.
module flint.java.security.cert.certstorespi;

import flint.java.security.cert.crl : CRL;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertStoreSpi sha256:6d62f31091e5d07140446e59656f4951d3bbf57058cfc3e4ab738fa388cf4225
/// The Service Provider Interface (SPI) for the `CertStore` class. All `CertStore` implementations must include a class
/// (the SPI class) that extends this class (`CertStoreSpi`), provides a constructor with a single argument of type
/// `CertStoreParameters`, and implements all of its methods. In general, instances of this class should only be
/// accessed through the `CertStore` class. For details, see the Java Cryptography Architecture. Concurrent Access The
/// public methods of all `CertStoreSpi` objects must be thread-safe. That is, multiple threads may concurrently invoke
/// these methods on a single `CertStoreSpi` object (or more than one) with no ill effects. This allows a
/// `CertPathBuilder` to search for a CRL while simultaneously searching for further certificates, for instance. Simple
/// `CertStoreSpi` implementations will probably ensure thread safety by adding a `synchronized` keyword to their
/// `engineGetCertificates` and `engineGetCRLs` methods. More sophisticated ones may allow truly concurrent access.
abstract class CertStoreSpi
{
    // port:pending java.security.cert.CertStoreSpi#<init>(CertStoreParameters): type java.security.cert.CertStoreParameters is not mapped to a D symbol

    // port:pending java.security.cert.CertStoreSpi#engineGetCRLs(CRLSelector): type java.security.cert.CRLSelector is not mapped to a D symbol

    // port:pending java.security.cert.CertStoreSpi#engineGetCertificates(CertSelector): type java.security.cert.Certificate is not mapped to a D symbol
}
// port:end
