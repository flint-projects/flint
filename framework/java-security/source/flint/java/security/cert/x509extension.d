/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// X509Extension.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.X509Extension`.
module flint.java.security.cert.x509extension;

import flint.java.util.set : Set;



@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.X509Extension sha256:f4741a395a7c1caa5f88cccbb49a0893ae39661d5061a14af93f771022e5b830
/// Interface for an X.509 extension. The extensions defined for X.509 v3 `Certificates` and v2 `CRLs` (Certificate
/// Revocation Lists) provide methods for associating additional attributes with users or public keys, for managing the
/// certification hierarchy, and for managing CRL distribution. The X.509 extensions format also allows communities to
/// define private extensions to carry information unique to those communities. Each extension in a certificate/CRL may
/// be designated as critical or non-critical. A certificate/CRL-using system (an application validating a
/// certificate/CRL) must reject the certificate/CRL if it encounters a critical extension it does not recognize. A
/// non-critical extension may be ignored if it is not recognized. The ASN.1 definition for this is: Extensions ::=
/// SEQUENCE SIZE (1..MAX) OF Extension Extension ::= SEQUENCE { extnId OBJECT IDENTIFIER, critical BOOLEAN DEFAULT
/// FALSE, extnValue OCTET STRING -- contains a DER encoding of a value -- of the type registered for use with -- the
/// extnId object identifier value } Since not all extensions are known, the `getExtensionValue` method returns the
/// DER-encoded OCTET STRING of the extension value (i.e., the `extnValue`). This can then be handled by a Class that
/// understands the extension.
interface X509Extension
{
    /// Check if there is a critical extension that is not supported.
    bool hasUnsupportedCriticalExtension();

    /// Gets a Set of the OID strings for the extension(s) marked CRITICAL in the certificate/CRL managed by the object
    /// implementing this interface. Here is sample code to get a Set of critical extensions from an X509Certificate and
    /// print the OIDs: `X509Certificate cert = null; try (InputStream inStrm = new FileInputStream("DER-encoded-Cert"))
    /// { CertificateFactory cf = CertificateFactory.getInstance("X.509"); cert =
    /// (X509Certificate)cf.generateCertificate(inStrm);` Set<String> critSet = cert.getCriticalExtensionOIDs(); if
    /// (critSet != null && !critSet.isEmpty()) { System.out.println("Set of critical extensions:"); for (String oid :
    /// critSet) { System.out.println(oid); } } }
    Set!(string) getCriticalExtensionOIDs();

    /// Gets a Set of the OID strings for the extension(s) marked NON-CRITICAL in the certificate/CRL managed by the
    /// object implementing this interface. Here is sample code to get a Set of non-critical extensions from an X509CRL
    /// revoked certificate entry and print the OIDs: `CertificateFactory cf = null; X509CRL crl = null; try
    /// (InputStream inStrm = new FileInputStream("DER-encoded-CRL")) { cf = CertificateFactory.getInstance("X.509");
    /// crl = (X509CRL)cf.generateCRL(inStrm);` byte[] certData = <DER-encoded certificate data> ByteArrayInputStream
    /// bais = new ByteArrayInputStream(certData); X509Certificate cert = (X509Certificate)cf.generateCertificate(bais);
    /// X509CRLEntry badCert = crl.getRevokedCertificate(cert.getSerialNumber()); if (badCert != null) { Set<String>
    /// nonCritSet = badCert.getNonCriticalExtensionOIDs(); if (nonCritSet != null) for (String oid : nonCritSet) {
    /// System.out.println(oid); } } }
    Set!(string) getNonCriticalExtensionOIDs();

    /// Gets the DER-encoded OCTET string for the extension value (extnValue) identified by the passed-in `oid` String.
    /// The `oid` string is represented by a set of nonnegative whole numbers separated by periods. For example: <table
    /// class="striped"> <caption style="display:none">Examples of OIDs and extension names</caption> <thead> <tr> <th
    /// scope="col">OID (Object Identifier)</th> <th scope="col">Extension Name</th></tr> </thead> <tbody
    /// style="text-align:left"> <tr><th scope="row">2.5.29.14</th> <td>SubjectKeyIdentifier</td></tr> <tr><th
    /// scope="row">2.5.29.15</th> <td>KeyUsage</td></tr> <tr><th scope="row">2.5.29.16</th>
    /// <td>PrivateKeyUsage</td></tr> <tr><th scope="row">2.5.29.17</th> <td>SubjectAlternativeName</td></tr> <tr><th
    /// scope="row">2.5.29.18</th> <td>IssuerAlternativeName</td></tr> <tr><th scope="row">2.5.29.19</th>
    /// <td>BasicConstraints</td></tr> <tr><th scope="row">2.5.29.30</th> <td>NameConstraints</td></tr> <tr><th
    /// scope="row">2.5.29.33</th> <td>PolicyMappings</td></tr> <tr><th scope="row">2.5.29.35</th>
    /// <td>AuthorityKeyIdentifier</td></tr> <tr><th scope="row">2.5.29.36</th> <td>PolicyConstraints</td></tr> </tbody>
    /// </table>
    byte[] getExtensionValue(string oid);
}
// port:end
