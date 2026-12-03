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
// CertStore.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertStore`.
module flint.java.security.cert.certstore;

import flint.java.security.cert.crl : CRL;
import flint.java.security.cert.crlselector : CRLSelector;
import flint.java.security.cert.certselector : CertSelector;
import flint.java.security.cert.certstoreparameters : CertStoreParameters;
import flint.java.security.cert.certstorespi : CertStoreSpi;
import flint.java.security.cert.certificate : Certificate;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.provider : Provider;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertStore sha256:5a44c4190f13549451e4b0711c49714b057cca9dd473546944a4961cb7fd7dc7
/// A class for retrieving `Certificate`s and `CRL`s from a repository. This class uses a provider-based architecture.
/// To create a `CertStore`, call one of the static `getInstance` methods, passing in the type of `CertStore` desired,
/// any applicable initialization parameters and optionally the name of the provider desired. Once the `CertStore` has
/// been created, it can be used to retrieve `Certificate`s and `CRL`s by calling its `selector) getCertificates` and
/// `selector) getCRLs` methods. Unlike a `KeyStore`, which provides access to a cache of private keys and trusted
/// certificates, a `CertStore` is designed to provide access to a potentially vast repository of untrusted certificates
/// and CRLs. For example, an LDAP implementation of `CertStore` provides access to certificates and CRLs stored in one
/// or more directories using the LDAP protocol and the schema as defined in the RFC service attribute. Every
/// implementation of the Java platform is required to support the following standard `CertStore` type: `Collection`
/// This type is described in the <a href= "{@docRoot}/../specs/security/standard-names.html#certstore-types"> CertStore
/// section</a> of the Java Security Standard Algorithm Names Specification. Consult the release documentation for your
/// implementation to see if any other types are supported. Concurrent Access All public methods of `CertStore` objects
/// must be thread-safe. That is, multiple threads may concurrently invoke these methods on a single `CertStore` object
/// (or more than one) with no ill effects. This allows a `CertPathBuilder` to search for a CRL while simultaneously
/// searching for further certificates, for instance. The static methods of this class are also guaranteed to be
/// thread-safe. Multiple threads may concurrently invoke the static methods defined in this class with no ill effects.
class CertStore
{
    private enum string CERTSTORE_TYPE = "certstore.type";
    private CertStoreSpi storeSpi;
    private Provider provider;
    private string type;
    private CertStoreParameters params;

    @disable this();

    /// Returns the type of this `CertStore`.
    final string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns the provider of this `CertStore`.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    // port:pending java.security.cert.CertStore#<init>(CertStoreSpi,Provider,String,CertStoreParameters): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getCRLs(CRLSelector): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getCertStoreParameters(): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getCertificates(CertSelector): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getDefaultType(): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getInstance(String,CertStoreParameters): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getInstance(String,CertStoreParameters,Provider): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#getInstance(String,CertStoreParameters,String): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertStore#handleException(NoSuchAlgorithmException): the body is not written yet (--strip-pending)
}
// port:end
