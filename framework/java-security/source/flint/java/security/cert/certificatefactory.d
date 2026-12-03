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
// CertificateFactory.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertificateFactory`.
module flint.java.security.cert.certificatefactory;

import flint.java.security.cert.crl : CRL;
import flint.java.security.cert.certificatefactoryspi : CertificateFactorySpi;
import flint.java.security.provider : Provider;
import flint.java.security.cert.certpath : CertPath;
import flint.java.security.cert.certificate : Certificate;
import flint.java.io.inputstream : InputStream;
import flint.java.util.iterator : Iterator;
import flint.java.util.list : List;
import flint.java.util.collection : Collection;
import flint.java.security.cert.certificateexception : CertificateException;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertificateFactory sha256:651fb52035c79f0d2eb496a10682588c56dbfe6d807c3bd9e096a1f046ff8e1d
/// This class defines the functionality of a certificate factory, which is used to generate certificate, certification
/// path (`CertPath`) and certificate revocation list (CRL) objects from their encodings. For encodings consisting of
/// multiple certificates, use `generateCertificates` when you want to parse a collection of possibly unrelated
/// certificates. Otherwise, use `generateCertPath` when you want to generate a `CertPath` (a certificate chain) and
/// subsequently validate it with a `CertPathValidator`. A certificate factory for X.509 must return certificates that
/// are an instance of `java.security.cert.X509Certificate`, and CRLs that are an instance of
/// `java.security.cert.X509CRL`. The following example reads a file with Base64 encoded certificates, which are each
/// bounded at the beginning by -----BEGIN CERTIFICATE-----, and bounded at the end by -----END CERTIFICATE-----. We
/// convert the `FileInputStream` (which does not support `mark` and `reset`) to a `BufferedInputStream` (which supports
/// those methods), so that each call to `generateCertificate` consumes only one certificate, and the read position of
/// the input stream is positioned to the next certificate in the file: `FileInputStream fis = new
/// FileInputStream(filename); BufferedInputStream bis = new BufferedInputStream(fis); CertificateFactory cf =
/// CertificateFactory.getInstance("X.509"); while (bis.available() > 0) { Certificate cert =
/// cf.generateCertificate(bis); System.out.println(cert.toString());` } The following example parses a PKCS#7-formatted
/// certificate reply stored in a file and extracts all the certificates from it: FileInputStream fis = new
/// FileInputStream(filename); CertificateFactory cf = CertificateFactory.getInstance("X.509"); Collection c =
/// cf.generateCertificates(fis); Iterator i = c.iterator(); while (i.hasNext()) { Certificate cert =
/// (Certificate)i.next(); System.out.println(cert); } Every implementation of the Java platform is required to support
/// the following standard `CertificateFactory` type: `X.509` and the following standard `CertPath` encodings: `PKCS7`
/// `PkiPath` The type and encodings are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#certificatefactory-types"> CertificateFactory section</a> and the
/// <a href= "{@docRoot}/../specs/security/standard-names.html#certpath-encodings"> CertPath Encodings section</a> of
/// the Java Security Standard Algorithm Names Specification. Consult the release documentation for your implementation
/// to see if any other types or encodings are supported.
class CertificateFactory
{
    private string type;
    private Provider provider;
    private CertificateFactorySpi certFacSpi;

    /// Creates a CertificateFactory object of the given type, and encapsulates the given provider implementation (SPI
    /// object) in it.
    protected this(CertificateFactorySpi certFacSpi, Provider provider, string type)
    {
        this.certFacSpi = certFacSpi;
        this.provider = provider;
        this.type = type;
    }

    /// Returns a certificate factory object that implements the specified certificate type. This method traverses the
    /// list of registered security Providers, starting with the most preferred Provider. A new CertificateFactory
    /// object encapsulating the CertificateFactorySpi implementation from the first Provider that supports the
    /// specified type is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static CertificateFactory getInstance(string type)
    {
        // port:body java.security.cert.CertificateFactory#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.cert.certificateexception : CertificateException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (type is null)
            throw new NullPointerException("null type name");
        // The pinned OpenSSL backs no CertificateFactory service yet (an X.509 engine over d2i_X509 is pending): the
        // build-time table lists none, so the lookup fails as Java's does.
        try
        {
            getService(ServiceType.certificateFactory, type);
            throw new NoSuchAlgorithmException(type ~ " CertificateFactory not available");
        }
        catch (NoSuchAlgorithmException e)
            throw new CertificateException(type ~ " not found", e);
        // port:end-body
    }

    /// Returns a certificate factory object for the specified certificate type. A new CertificateFactory object
    /// encapsulating the CertificateFactorySpi implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static CertificateFactory getInstance(string type, string provider)
    {
        // port:body java.security.cert.CertificateFactory#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.cert.certificateexception : CertificateException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (type is null)
            throw new NullPointerException("null type name");
        // The pinned OpenSSL backs no CertificateFactory service yet (an X.509 engine over d2i_X509 is pending): the
        // build-time table lists none, so the lookup fails as Java's does.
        try
        {
            getService(ServiceType.certificateFactory, type, provider);
            throw new NoSuchAlgorithmException(type ~ " CertificateFactory not available");
        }
        catch (NoSuchAlgorithmException e)
            throw new CertificateException(type ~ " not found", e);
        // port:end-body
    }

    /// Returns a certificate factory object for the specified certificate type. A new CertificateFactory object
    /// encapsulating the CertificateFactorySpi implementation from the specified Provider object is returned. Note that
    /// the specified Provider object does not have to be registered in the provider list.
    static CertificateFactory getInstance(string type, Provider provider)
    {
        // port:body java.security.cert.CertificateFactory#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.cert.certificateexception : CertificateException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (type is null)
            throw new NullPointerException("null type name");
        // The pinned OpenSSL backs no CertificateFactory service yet (an X.509 engine over d2i_X509 is pending): the
        // build-time table lists none, so the lookup fails as Java's does.
        try
        {
            getService(ServiceType.certificateFactory, type, provider);
            throw new NoSuchAlgorithmException(type ~ " CertificateFactory not available");
        }
        catch (NoSuchAlgorithmException e)
            throw new CertificateException(type ~ " not found", e);
        // port:end-body
    }

    /// Returns the provider of this certificate factory.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the name of the certificate type associated with this certificate factory.
    final string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    // port:pending java.security.cert.CertificateFactory#generateCRL(InputStream): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCRLs(InputStream): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCertPath(InputStream): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCertPath(InputStream,String): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCertPath(List): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCertificate(InputStream): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#generateCertificates(InputStream): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.CertificateFactory#getCertPathEncodings(): the body is not written yet (--strip-pending)
}

@("port:oracle java.security.cert.CertificateFactory#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!CertificateException(collectException(CertificateFactory.getInstance(""))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("a"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("abc"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("ABC"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("a-b"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("rwx"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("rw-r--r--"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("0"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("123"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("-1"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance(" "))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("\u00E9t\u00E9"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("\U0001F600"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("\uFFFD"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("null type name"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance("CertificateFactory"))));
    assert(threw!CertificateException(collectException(CertificateFactory.getInstance(" not found"))));
}

@("port:oracle java.security.cert.CertificateFactory#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("a", cast(Provider) null))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("abc", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("ABC", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("a-b", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("rwx", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("0", cast(Provider) null))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("123", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("null type name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("CertificateFactory", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance(" not found", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.cert.CertificateFactory#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance(" ", " "))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("null type name", "null type name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(CertificateFactory.getInstance("CertificateFactory", "CertificateFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance(" not found", " not found"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("\U0001F600", "a"))));
    {
        auto thrown = collectException(CertificateFactory.getInstance("\U0001F600", "null type name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("-1", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("null type name", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("a", " not found"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("", " "))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("", " not found"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("abc", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("abc", "\U0001F600"))));
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("ABC", ""))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("\U0001F600", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("0", "null type name"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("0", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("0", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rw-r--r--", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rw-r--r--", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("0", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rw-r--r--", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("123", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("\uFFFD", "\U0001F600"))));
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("-1", ""))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance(" ", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance(" not found", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("-1", "CertificateFactory"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance(" not found", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("abc", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("rwx", "rwx"))));
    assert(threw!IllegalArgumentException(collectException(CertificateFactory.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(CertificateFactory.getInstance("a-b", "a"))));
}
// port:end
