/*
 * Copyright (c) 2000, 2022, Oracle and/or its affiliates. All rights reserved.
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
// PolicyQualifierInfo.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.PolicyQualifierInfo`.
module flint.java.security.cert.policyqualifierinfo;

import flint.java.util : Set;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.PolicyQualifierInfo sha256:20231b182dce3725f6c1263525a2ba9536bef03c9e89f0810810e10e75e4db5a
/// An immutable policy qualifier represented by the ASN.1 PolicyQualifierInfo structure. The ASN.1 definition is as
/// follows: PolicyQualifierInfo ::= SEQUENCE { policyQualifierId PolicyQualifierId, qualifier ANY DEFINED BY
/// policyQualifierId } A certificate policies extension, if present in an X.509 version 3 certificate, contains a
/// sequence of one or more policy information terms, each of which consists of an object identifier (OID) and optional
/// qualifiers. In an end-entity certificate, these policy information terms indicate the policy under which the
/// certificate has been issued and the purposes for which the certificate may be used. In a CA certificate, these
/// policy information terms limit the set of policies for certification paths which include this certificate. A `Set`
/// of `PolicyQualifierInfo` objects are returned by the `PolicyNode.getPolicyQualifiers` method. This allows
/// applications with specific policy requirements to process and validate each policy qualifier. Applications that need
/// to process policy qualifiers should explicitly set the `policyQualifiersRejected` flag to false (by calling the
/// `PKIXParameters.setPolicyQualifiersRejected` method) before validating a certification path. Note that the PKIX
/// certification path validation algorithm specifies that any policy qualifier in a certificate policies extension that
/// is marked critical must be processed and validated. Otherwise, the certification path must be rejected. If the
/// `policyQualifiersRejected` flag is set to false, it is up to the application to validate all policy qualifiers in
/// this manner in order to be PKIX compliant. Concurrent Access All `PolicyQualifierInfo` objects must be immutable and
/// thread-safe. That is, multiple threads may concurrently invoke the methods defined in this class on a single
/// `PolicyQualifierInfo` object (or more than one) with no ill effects. Requiring `PolicyQualifierInfo` objects to be
/// immutable and thread-safe allows them to be passed around to various pieces of code without worrying about
/// coordinating access.
class PolicyQualifierInfo
{
    private byte[] mEncoded;
    private string mId;
    private byte[] mData;
    private string pqiString;

    /// Creates an instance of `PolicyQualifierInfo` from the encoded bytes. The encoded byte array is copied on
    /// construction.
    this(byte[] encoded)
    {
        // port:body java.security.cert.PolicyQualifierInfo#<init>(byte)
        assert(0, "port:body java.security.cert.PolicyQualifierInfo#<init>(byte)");
        // port:end-body
    }

    /// Returns the `policyQualifierId` field of this `PolicyQualifierInfo`. The `policyQualifierId` is an Object
    /// Identifier (OID) represented by a set of nonnegative integers separated by periods.
    final string getPolicyQualifierId() const pure nothrow @nogc
    {
        return this.mId;
    }

    /// Returns the ASN.1 DER encoded form of this `PolicyQualifierInfo`.
    final byte[] getEncoded()
    {
        // port:body java.security.cert.PolicyQualifierInfo#getEncoded()
        assert(0, "port:body java.security.cert.PolicyQualifierInfo#getEncoded()");
        // port:end-body
    }

    /// Returns the ASN.1 DER encoded form of the `qualifier` field of this `PolicyQualifierInfo`.
    final byte[] getPolicyQualifier()
    {
        // port:body java.security.cert.PolicyQualifierInfo#getPolicyQualifier()
        assert(0, "port:body java.security.cert.PolicyQualifierInfo#getPolicyQualifier()");
        // port:end-body
    }

    /// Return a printable representation of this `PolicyQualifierInfo`.
    override string toString()
    {
        // port:body java.security.cert.PolicyQualifierInfo#toString()
        assert(0, "port:body java.security.cert.PolicyQualifierInfo#toString()");
        // port:end-body
    }
}
// port:end
