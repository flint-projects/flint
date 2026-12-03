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

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertStore sha256:ce7c4d5f9cd9a27fe39c8a6eb97c543e51ef1d7c927ba2220870e47610b4a242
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

    /// Creates a `CertStore` object of the given type, and encapsulates the given provider implementation (SPI object)
    /// in it.
    protected this(CertStoreSpi storeSpi, Provider provider, string type, CertStoreParameters params)
    {
        // port:body java.security.cert.CertStore#<init>(CertStoreSpi,Provider,String,CertStoreParameters)
        assert(0, "port:body java.security.cert.CertStore#<init>(CertStoreSpi,Provider,String,CertStoreParameters)");
        // port:end-body
    }

    /// Returns a `Collection` of `Certificate`s that match the specified selector. If no `Certificate`s match the
    /// selector, an empty `Collection` will be returned. For some `CertStore` types, the resulting `Collection` may not
    /// contain all of the `Certificate`s that match the selector. For instance, an LDAP `CertStore` may not search all
    /// entries in the directory. Instead, it may just search entries that are likely to contain the `Certificate`s it
    /// is looking for. Some `CertStore` implementations (especially LDAP `CertStore`s) may throw a `CertStoreException`
    /// unless a non-null `CertSelector` is provided that includes specific criteria that can be used to find the
    /// certificates. Issuer and/or subject names are especially useful criteria.
    final Collection!(Certificate) getCertificates(CertSelector selector)
    {
        // port:body java.security.cert.CertStore#getCertificates(CertSelector)
        assert(0, "port:body java.security.cert.CertStore#getCertificates(CertSelector)");
        // port:end-body
    }

    /// Returns a `Collection` of `CRL`s that match the specified selector. If no `CRL`s match the selector, an empty
    /// `Collection` will be returned. For some `CertStore` types, the resulting `Collection` may not contain all of the
    /// `CRL`s that match the selector. For instance, an LDAP `CertStore` may not search all entries in the directory.
    /// Instead, it may just search entries that are likely to contain the `CRL`s it is looking for. Some `CertStore`
    /// implementations (especially LDAP `CertStore`s) may throw a `CertStoreException` unless a non-null `CRLSelector`
    /// is provided that includes specific criteria that can be used to find the CRLs. Issuer names and/or the
    /// certificate to be checked are especially useful.
    final Collection!(CRL) getCRLs(CRLSelector selector)
    {
        // port:body java.security.cert.CertStore#getCRLs(CRLSelector)
        assert(0, "port:body java.security.cert.CertStore#getCRLs(CRLSelector)");
        // port:end-body
    }

    /// Returns a `CertStore` object that implements the specified `CertStore` type and is initialized with the
    /// specified parameters. This method traverses the list of registered security Providers, starting with the most
    /// preferred Provider. A new CertStore object encapsulating the CertStoreSpi implementation from the first Provider
    /// that supports the specified type is returned. Note that the list of registered providers may be retrieved via
    /// the `Security.getProviders()` method. The `CertStore` that is returned is initialized with the specified
    /// `CertStoreParameters`. The type of parameters needed may vary between different types of `CertStore`s. Note that
    /// the specified `CertStoreParameters` object is cloned.
    static CertStore getInstance(string type, CertStoreParameters params)
    {
        // port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters)
        assert(0, "port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters)");
        // port:end-body
    }

    private static CertStore handleException(NoSuchAlgorithmException e)
    {
        // port:body java.security.cert.CertStore#handleException(NoSuchAlgorithmException)
        assert(0, "port:body java.security.cert.CertStore#handleException(NoSuchAlgorithmException)");
        // port:end-body
    }

    /// Returns a `CertStore` object that implements the specified `CertStore` type. A new CertStore object
    /// encapsulating the CertStoreSpi implementation from the specified provider is returned. The specified provider
    /// must be registered in the security provider list. Note that the list of registered providers may be retrieved
    /// via the `Security.getProviders()` method. The `CertStore` that is returned is initialized with the specified
    /// `CertStoreParameters`. The type of parameters needed may vary between different types of `CertStore`s. Note that
    /// the specified `CertStoreParameters` object is cloned.
    static CertStore getInstance(string type, CertStoreParameters params, string provider)
    {
        // port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters,String)
        assert(0, "port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters,String)");
        // port:end-body
    }

    /// Returns a `CertStore` object that implements the specified `CertStore` type. A new CertStore object
    /// encapsulating the CertStoreSpi implementation from the specified Provider object is returned. Note that the
    /// specified Provider object does not have to be registered in the provider list. The `CertStore` that is returned
    /// is initialized with the specified `CertStoreParameters`. The type of parameters needed may vary between
    /// different types of `CertStore`s. Note that the specified `CertStoreParameters` object is cloned.
    static CertStore getInstance(string type, CertStoreParameters params, Provider provider)
    {
        // port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters,Provider)
        assert(0, "port:body java.security.cert.CertStore#getInstance(String,CertStoreParameters,Provider)");
        // port:end-body
    }

    /// Returns the parameters used to initialize this `CertStore`. Note that the `CertStoreParameters` object is cloned
    /// before it is returned.
    final CertStoreParameters getCertStoreParameters()
    {
        // port:body java.security.cert.CertStore#getCertStoreParameters()
        assert(0, "port:body java.security.cert.CertStore#getCertStoreParameters()");
        // port:end-body
    }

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

    /// Returns the default `CertStore` type as specified by the `certstore.type` security property, or the string
    /// `"LDAP"` if no such property exists. The default `CertStore` type can be used by applications that do not want
    /// to use a hard-coded type when calling one of the `getInstance` methods, and want to provide a default
    /// `CertStore` type in case a user does not specify its own. The default `CertStore` type can be changed by setting
    /// the value of the `certstore.type` security property to the desired type.
    static string getDefaultType()
    {
        // port:body java.security.cert.CertStore#getDefaultType()
        assert(0, "port:body java.security.cert.CertStore#getDefaultType()");
        // port:end-body
    }
}
// port:end
