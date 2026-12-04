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
// CertPathBuilder.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathBuilder`.
module flint.java.security.cert.certpathbuilder;

import flint.java.security.cert.certpathbuilderspi : CertPathBuilderSpi;
import flint.java.security.cert.certpathchecker : CertPathChecker;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.security.cert.certpathbuilderresult : CertPathBuilderResult;
import flint.java.security.cert.certpathparameters : CertPathParameters;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathBuilder sha256:19d021c71535cc975fa949233cfb0dacf67ea29c1c533e6cc81a3f02c6413906
/// A class for building certification paths (also known as certificate chains). This class uses a provider-based
/// architecture. To create a `CertPathBuilder`, call one of the static `getInstance` methods, passing in the algorithm
/// name of the `CertPathBuilder` desired and optionally the name of the provider desired. Once a `CertPathBuilder`
/// object has been created, certification paths can be constructed by calling the `build` method and passing it an
/// algorithm-specific set of parameters. If successful, the result (including the `CertPath` that was built) is
/// returned in an object that implements the `CertPathBuilderResult` interface. The `getRevocationChecker` method
/// allows an application to specify additional algorithm-specific parameters and options used by the `CertPathBuilder`
/// when checking the revocation status of certificates. Here is an example demonstrating how it is used with the PKIX
/// algorithm: CertPathBuilder cpb = CertPathBuilder.getInstance("PKIX"); PKIXRevocationChecker rc =
/// (PKIXRevocationChecker)cpb.getRevocationChecker(); rc.setOptions(EnumSet.of(Option.PREFER_CRLS));
/// params.addCertPathChecker(rc); CertPathBuilderResult cpbr = cpb.build(params); Every implementation of the Java
/// platform is required to support the following standard `CertPathBuilder` algorithm: `PKIX` This algorithm is
/// described in the <a href= "{@docRoot}/../specs/security/standard-names.html#certpathbuilder-algorithms">
/// CertPathBuilder section</a> of the Java Security Standard Algorithm Names Specification. Consult the release
/// documentation for your implementation to see if any other algorithms are supported. Concurrent Access The static
/// methods of this class are guaranteed to be thread-safe. Multiple threads may concurrently invoke the static methods
/// defined in this class with no ill effects. However, this is not true for the non-static methods defined by this
/// class. Unless otherwise documented by a specific provider, threads that need to access a single `CertPathBuilder`
/// instance concurrently should synchronize amongst themselves and provide the necessary locking. Multiple threads each
/// manipulating a different `CertPathBuilder` instance need not synchronize.
class CertPathBuilder
{
    private enum string CPB_TYPE = "certpathbuilder.type";
    private CertPathBuilderSpi builderSpi;
    private Provider provider;
    private string algorithm;

    /// Creates a `CertPathBuilder` object of the given algorithm, and encapsulates the given provider implementation
    /// (SPI object) in it.
    protected this(CertPathBuilderSpi builderSpi, Provider provider, string algorithm)
    {
        this.builderSpi = builderSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns a `CertPathBuilder` object that implements the specified algorithm. This method traverses the list of
    /// registered security Providers, starting with the most preferred Provider. A new CertPathBuilder object
    /// encapsulating the CertPathBuilderSpi implementation from the first Provider that supports the specified
    /// algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static CertPathBuilder getInstance(string algorithm)
    {
        // port:body java.security.cert.CertPathBuilder#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathBuilder service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathBuilder, algorithm);
        throw new NoSuchAlgorithmException(algorithm ~ " CertPathBuilder not available");
        // port:end-body
    }

    /// Returns a `CertPathBuilder` object that implements the specified algorithm. A new CertPathBuilder object
    /// encapsulating the CertPathBuilderSpi implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static CertPathBuilder getInstance(string algorithm, string provider)
    {
        // port:body java.security.cert.CertPathBuilder#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathBuilder service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathBuilder, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns a `CertPathBuilder` object that implements the specified algorithm. A new CertPathBuilder object
    /// encapsulating the CertPathBuilderSpi implementation from the specified Provider object is returned. Note that
    /// the specified Provider object does not have to be registered in the provider list.
    static CertPathBuilder getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.cert.CertPathBuilder#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathBuilder service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathBuilder, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the provider of this `CertPathBuilder`.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the name of the algorithm of this `CertPathBuilder`.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Attempts to build a certification path using the specified algorithm parameter set.
    final CertPathBuilderResult build(CertPathParameters params)
    {
        // port:translated java.security.cert.CertPathBuilder#build(CertPathParameters): B1 B3 B12 B22
        if (builderSpi is null)
            throwNullPointerException();
        return builderSpi.engineBuild(params);
    }

    /// Returns the default `CertPathBuilder` type as specified by the `certpathbuilder.type` security property, or the
    /// string `"PKIX"` if no such property exists. The default `CertPathBuilder` type can be used by applications that
    /// do not want to use a hard-coded type when calling one of the `getInstance` methods, and want to provide a
    /// default type in case a user does not specify its own. The default `CertPathBuilder` type can be changed by
    /// setting the value of the `certpathbuilder.type` security property to the desired type.
    static string getDefaultType()
    {
        // port:body java.security.cert.CertPathBuilder#getDefaultType()
        // Security.getProperty("certpathbuilder.type") is unset in Temurin's java.security; Flint has no security properties file.
        return "PKIX";
        // port:end-body
    }

    /// Returns a `CertPathChecker` that the encapsulated `CertPathBuilderSpi` implementation uses to check the
    /// revocation status of certificates. A PKIX implementation returns objects of type `PKIXRevocationChecker`. Each
    /// invocation of this method returns a new instance of `CertPathChecker`. The primary purpose of this method is to
    /// allow callers to specify additional input parameters and options specific to revocation checking. See the class
    /// description for an example.
    final CertPathChecker getRevocationChecker()
    {
        // port:translated java.security.cert.CertPathBuilder#getRevocationChecker(): B1 B3 B12 B22
        if (builderSpi is null)
            throwNullPointerException();
        return builderSpi.engineGetRevocationChecker();
    }
}

@("port:oracle java.security.cert.CertPathBuilder#build(CertPathParameters)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "a").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "abc").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "ABC").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "a-b").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "rwx").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "rw-r--r--").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "0").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "123").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "-1").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, " ").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\U0001F600").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\uFFFD").build(cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.cert.CertPathBuilder#getDefaultType()")
unittest
{
    assert(CertPathBuilder.getDefaultType() == "PKIX");
}

@("port:oracle java.security.cert.CertPathBuilder#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathBuilder.getInstance("CertPathBuilder"))));
}

@("port:oracle java.security.cert.CertPathBuilder#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("rwx", cast(Provider) null))));
    {
        auto thrown = collectException(CertPathBuilder.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathBuilder.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathBuilder.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathBuilder.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathBuilder.getInstance("CertPathBuilder", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.cert.CertPathBuilder#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance(" ", " "))));
    {
        auto thrown = collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(CertPathBuilder.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(CertPathBuilder.getInstance("CertPathBuilder", "CertPathBuilder"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("-1", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("null algorithm name", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("CertPathBuilder", " "))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a-b", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("abc", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("0", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\U0001F600", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", " "))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("123", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("ABC", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("-1", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a-b", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("ABC", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a-b", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a", "123"))));
    {
        auto thrown = collectException(CertPathBuilder.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("rwx", " "))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("CertPathBuilder", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\u00E9t\u00E9", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("a-b", "0"))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("\U0001F600", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("\U0001F600", "-1"))));
    assert(threw!IllegalArgumentException(collectException(CertPathBuilder.getInstance("abc", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("-1", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathBuilder.getInstance("123", "123"))));
}

@("port:oracle java.security.cert.CertPathBuilder#getRevocationChecker()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "a").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "abc").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "ABC").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "a-b").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "rwx").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "rw-r--r--").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "0").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "123").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "-1").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, " ").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\U0001F600").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathBuilder(cast(CertPathBuilderSpi) null,
                cast(Provider) null, "\uFFFD").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
