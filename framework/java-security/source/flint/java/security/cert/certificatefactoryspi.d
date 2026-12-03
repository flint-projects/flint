/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// CertificateFactorySpi.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertificateFactorySpi`.
module flint.java.security.cert.certificatefactoryspi;

import flint.java.security.cert.crl : CRL;
import flint.java.io : InputStream;
import flint.java.util : Iterator;
import flint.java.util : List;
import flint.java.util : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertificateFactorySpi sha256:8d5b0a3aa55de80b2237fe7c33a12efebbc116cbca2785782c11ea07917c578b
/// This class defines the Service Provider Interface (SPI) for the `CertificateFactory` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a certificate factory for a particular certificate type, e.g., X.509. Certificate factories are used to generate
/// certificate, certification path (`CertPath`) and certificate revocation list (CRL) objects from their encodings. A
/// certificate factory for X.509 must return certificates that are an instance of `java.security.cert.X509Certificate`,
/// and CRLs that are an instance of `java.security.cert.X509CRL`.
abstract class CertificateFactorySpi
{
    /// Returns an iteration of the `CertPath` encodings supported by this certificate factory, with the default
    /// encoding first. See the CertPath Encodings section in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#certpath-encodings"> Java Security Standard Algorithm Names
    /// Specification</a> for information about standard encoding names. Attempts to modify the returned `Iterator` via
    /// its `remove` method result in an `UnsupportedOperationException`. This method was added to version 1.4 of the
    /// Java 2 Platform Standard Edition. In order to maintain backwards compatibility with existing service providers,
    /// this method cannot be `abstract` and by default throws an `UnsupportedOperationException`.
    Iterator!string engineGetCertPathEncodings()
    {
        // port:body java.security.cert.CertificateFactorySpi#engineGetCertPathEncodings()
        assert(0, "port:body java.security.cert.CertificateFactorySpi#engineGetCertPathEncodings()");
        // port:end-body
    }

    /// Generates a certificate revocation list (CRL) object and initializes it with the data read from the input stream
    /// `inStream`. In order to take advantage of the specialized CRL format supported by this certificate factory, the
    /// returned CRL object can be typecast to the corresponding CRL class. For example, if this certificate factory
    /// implements X.509 CRLs, the returned CRL object can be typecast to the `X509CRL` class. Note that if the given
    /// input stream does not support `mark` and `reset`, this method will consume the entire input stream. Otherwise,
    /// each call to this method consumes one CRL and the read position of the input stream is positioned to the next
    /// available byte after the inherent end-of-CRL marker. If the data in the input stream does not contain an
    /// inherent end-of-CRL marker (other than EOF) and there is trailing data after the CRL is parsed, a `CRLException`
    /// is thrown.
    abstract CRL engineGenerateCRL(InputStream inStream);

    /// Returns a (possibly empty) collection view of the CRLs read from the given input stream `inStream`. In order to
    /// take advantage of the specialized CRL format supported by this certificate factory, each element in the returned
    /// collection view can be typecast to the corresponding CRL class. For example, if this certificate factory
    /// implements X.509 CRLs, the elements in the returned collection can be typecast to the `X509CRL` class. In the
    /// case of a certificate factory for X.509 CRLs, `inStream` may contain a single DER-encoded CRL. In addition,
    /// `inStream` may contain a PKCS#7 CRL set. This is a PKCS#7 SignedData object, with the only significant field
    /// being crls. In particular, the signature and the contents are ignored. This format allows multiple CRLs to be
    /// downloaded at once. If no CRLs are present, an empty collection is returned. Note that if the given input stream
    /// does not support `mark` and `reset`, this method will consume the entire input stream.
    abstract Collection!(CRL) engineGenerateCRLs(InputStream inStream);

    // port:pending java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream): type java.security.cert.CertPath is not mapped to a D symbol

    // port:pending java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream,String): type java.security.cert.CertPath is not mapped to a D symbol

    // port:pending java.security.cert.CertificateFactorySpi#engineGenerateCertPath(List): type java.security.cert.CertPath is not mapped to a D symbol

    // port:pending java.security.cert.CertificateFactorySpi#engineGenerateCertificate(InputStream): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.cert.CertificateFactorySpi#engineGenerateCertificates(InputStream): type java.security.cert.Certificate is not mapped to a D symbol
}
// port:end
