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
import flint.java.security.cert.certpath : CertPath;
import flint.java.security.cert.certificate : Certificate;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.io.inputstream : InputStream;
import flint.java.util.iterator : Iterator;
import flint.java.util.list : List;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertificateFactorySpi sha256:af755f64c738663a05240241c9b569ff6c52ecb74289298bfd4295145775ccb4
/// This class defines the Service Provider Interface (SPI) for the `CertificateFactory` class. All the abstract methods
/// in this class must be implemented by each cryptographic service provider who wishes to supply the implementation of
/// a certificate factory for a particular certificate type, e.g., X.509. Certificate factories are used to generate
/// certificate, certification path (`CertPath`) and certificate revocation list (CRL) objects from their encodings. A
/// certificate factory for X.509 must return certificates that are an instance of `java.security.cert.X509Certificate`,
/// and CRLs that are an instance of `java.security.cert.X509CRL`.
abstract class CertificateFactorySpi
{
    /// Generates a certificate object and initializes it with the data read from the input stream `inStream`. In order
    /// to take advantage of the specialized certificate format supported by this certificate factory, the returned
    /// certificate object can be typecast to the corresponding certificate class. For example, if this certificate
    /// factory implements X.509 certificates, the returned certificate object can be typecast to the `X509Certificate`
    /// class. In the case of a certificate factory for X.509 certificates, the certificate provided in `inStream` must
    /// be DER-encoded and may be supplied in binary or printable (Base64) encoding. If the certificate is provided in
    /// Base64 encoding, it must be bounded at the beginning by -----BEGIN CERTIFICATE-----, and must be bounded at the
    /// end by -----END CERTIFICATE-----. Note that if the given input stream does not support `mark` and `reset`, this
    /// method will consume the entire input stream. Otherwise, each call to this method consumes one certificate and
    /// the read position of the input stream is positioned to the next available byte after the inherent
    /// end-of-certificate marker. If the data in the input stream does not contain an inherent end-of-certificate
    /// marker (other than EOF) and there is trailing data after the certificate is parsed, a `CertificateException` is
    /// thrown.
    abstract Certificate engineGenerateCertificate(InputStream inStream);

    /// Generates a `CertPath` object and initializes it with the data read from the `InputStream` inStream. The data is
    /// assumed to be in the default encoding. This method was added to version 1.4 of the Java 2 Platform Standard
    /// Edition. In order to maintain backwards compatibility with existing service providers, this method cannot be
    /// `abstract` and by default throws an `UnsupportedOperationException`.
    CertPath engineGenerateCertPath(InputStream inStream)
    {
        // port:translated java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream): B11
        throw new UnsupportedOperationException();
    }

    /// Generates a `CertPath` object and initializes it with the data read from the `InputStream` inStream. The data is
    /// assumed to be in the specified encoding. This method was added to version 1.4 of the Java 2 Platform Standard
    /// Edition. In order to maintain backwards compatibility with existing service providers, this method cannot be
    /// `abstract` and by default throws an `UnsupportedOperationException`.
    CertPath engineGenerateCertPath(InputStream inStream, string encoding)
    {
        // port:translated java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream,String): B11
        throw new UnsupportedOperationException();
    }

    /// Generates a `CertPath` object and initializes it with a `List` of `Certificate`s. The certificates supplied must
    /// be of a type supported by the `CertificateFactory`. They will be copied out of the supplied `List` object. This
    /// method was added to version 1.4 of the Java 2 Platform Standard Edition. In order to maintain backwards
    /// compatibility with existing service providers, this method cannot be `abstract` and by default throws an
    /// `UnsupportedOperationException`.
    CertPath engineGenerateCertPath(List!(Certificate) certificates)
    {
        // port:translated java.security.cert.CertificateFactorySpi#engineGenerateCertPath(List): B11
        throw new UnsupportedOperationException();
    }

    /// Returns an iteration of the `CertPath` encodings supported by this certificate factory, with the default
    /// encoding first. See the CertPath Encodings section in the <a href=
    /// "{@docRoot}/../specs/security/standard-names.html#certpath-encodings"> Java Security Standard Algorithm Names
    /// Specification</a> for information about standard encoding names. Attempts to modify the returned `Iterator` via
    /// its `remove` method result in an `UnsupportedOperationException`. This method was added to version 1.4 of the
    /// Java 2 Platform Standard Edition. In order to maintain backwards compatibility with existing service providers,
    /// this method cannot be `abstract` and by default throws an `UnsupportedOperationException`.
    Iterator!string engineGetCertPathEncodings()
    {
        // port:translated java.security.cert.CertificateFactorySpi#engineGetCertPathEncodings(): B11
        throw new UnsupportedOperationException();
    }

    /// Returns a (possibly empty) collection view of the certificates read from the given input stream `inStream`. In
    /// order to take advantage of the specialized certificate format supported by this certificate factory, each
    /// element in the returned collection view can be typecast to the corresponding certificate class. For example, if
    /// this certificate factory implements X.509 certificates, the elements in the returned collection can be typecast
    /// to the `X509Certificate` class. In the case of a certificate factory for X.509 certificates, `inStream` may
    /// contain a single DER-encoded certificate in the formats described for `generateCertificate`. In addition,
    /// `inStream` may contain a PKCS#7 certificate chain. This is a PKCS#7 SignedData object, with the only significant
    /// field being certificates. In particular, the signature and the contents are ignored. This format allows multiple
    /// certificates to be downloaded at once. If no certificates are present, an empty collection is returned. Note
    /// that if the given input stream does not support `mark` and `reset`, this method will consume the entire input
    /// stream.
    abstract Collection!(Certificate) engineGenerateCertificates(InputStream inStream);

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
}

@("port:oracle java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, CertificateFactorySpi)];
    storage[] = __traits(initSymbol, CertificateFactorySpi)[];
    auto self = cast(CertificateFactorySpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(cast(InputStream) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.cert.CertificateFactorySpi#engineGenerateCertPath(InputStream,String)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, CertificateFactorySpi)];
    storage[] = __traits(initSymbol, CertificateFactorySpi)[];
    auto self = cast(CertificateFactorySpi) storage.ptr; // no constructor: the body never reads it
    // R26: 1 recorded case(s) with a null String argument are not replayed (a null D string is "").
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "a";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "abc";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "ABC";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "a-b";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "rwx";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "rw-r--r--";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "0";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "123";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "-1";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = " ";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "\u00E9t\u00E9";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "\U0001F600";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = cast(InputStream) null;
        auto a2 = "\uFFFD";
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1, a2));
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.cert.CertificateFactorySpi#engineGenerateCertPath(List)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, CertificateFactorySpi)];
    storage[] = __traits(initSymbol, CertificateFactorySpi)[];
    auto self = cast(CertificateFactorySpi) storage.ptr; // no constructor: the body never reads it
    {
        auto a1 = cast(List!(Certificate)) null;
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto a1 = List!(Certificate).of();
        auto thrown = collectException(self.CertificateFactorySpi.engineGenerateCertPath(a1));
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.cert.CertificateFactorySpi#engineGetCertPathEncodings()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, CertificateFactorySpi)];
    storage[] = __traits(initSymbol, CertificateFactorySpi)[];
    auto self = cast(CertificateFactorySpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.CertificateFactorySpi.engineGetCertPathEncodings());
        assert(threw!UnsupportedOperationException(thrown));
    }
}
// port:end
