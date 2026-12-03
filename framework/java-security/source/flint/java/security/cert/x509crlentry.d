/*
 * Copyright (c) 1997, 2020, Oracle and/or its affiliates. All rights reserved.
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
// X509CRLEntry.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.X509CRLEntry`.
module flint.java.security.cert.x509crlentry;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.cert.crlexception : CRLException;
import flint.java.util.date : Date;
import flint.java.security.cert.x509extension : X509Extension;
import flint.java.internal.arrays : checkIndex;
import flint.java.lang.javaobject : JavaObject;
import flint.java.util.list : List;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.X509CRLEntry sha256:91242f30b7b76ee2ae252e38cd5a201cd6722b4b1e029e74da07446956346b58
/// Abstract class for a revoked certificate in a CRL (Certificate Revocation List). The ASN.1 definition for
/// revokedCertificates is: revokedCertificates SEQUENCE OF SEQUENCE { userCertificate CertificateSerialNumber,
/// revocationDate ChoiceOfTime, crlEntryExtensions Extensions OPTIONAL -- if present, must be v2 } OPTIONAL
/// CertificateSerialNumber ::= INTEGER Extensions ::= SEQUENCE SIZE (1..MAX) OF Extension Extension ::= SEQUENCE {
/// extnId OBJECT IDENTIFIER, critical BOOLEAN DEFAULT FALSE, extnValue OCTET STRING -- contains a DER encoding of a
/// value -- of the type registered for use with -- the extnId object identifier value }
abstract class X509CRLEntry : X509Extension
{
    mixin JavaObject;

    /// Compares this CRL entry for equality with the given object. If the `other` object is an `instanceof`
    /// `X509CRLEntry`, then its encoded form (the inner SEQUENCE) is retrieved and compared with the encoded form of
    /// this CRL entry.
    bool equals(Object other)
    {
        // port:body java.security.cert.X509CRLEntry#equals(Object)
        assert(0, "port:body java.security.cert.X509CRLEntry#equals(Object)");
        // port:end-body
    }

    /// Returns a hashcode value for this CRL entry from its encoded form.
    int hashCode()
    {
        // port:translated java.security.cert.X509CRLEntry#hashCode(): B1 B2 B3 B4 B5 B8 B9 B10 B12 B28 B31
        int retval = 0;
        try
        {
            byte[] entryData = getEncoded();
            for (int i = 1; i < (cast(int) entryData.length); i++)
                retval += (entryData[checkIndex(i, entryData.length)] * i);
        }
        catch (CRLException ce)
        {
            return retval;
        }
        return retval;
    }

    /// Returns the ASN.1 DER-encoded form of this CRL Entry, that is the inner SEQUENCE.
    abstract byte[] getEncoded();

    /// Gets the serial number from this X509CRLEntry, the userCertificate.
    abstract BigInteger getSerialNumber();

    /// Gets the revocation date from this X509CRLEntry, the revocationDate.
    abstract Date getRevocationDate();

    /// Returns true if this CRL entry has extensions.
    abstract bool hasExtensions();

    /// Returns a string representation of this CRL entry.
    override abstract string toString();

    // port:pending java.security.cert.X509CRLEntry#getCertificateIssuer(): type javax.security.auth.x500.X500Principal is not mapped to a D symbol

    // port:pending java.security.cert.X509CRLEntry#getRevocationReason(): type java.security.cert.CRLReason is not mapped to a D symbol
}
// port:end
