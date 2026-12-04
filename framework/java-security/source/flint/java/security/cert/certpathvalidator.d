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
// CertPathValidator.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathValidator`.
module flint.java.security.cert.certpathvalidator;

import flint.java.security.cert.certpathchecker : CertPathChecker;
import flint.java.security.cert.certpathvalidatorspi : CertPathValidatorSpi;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.security.cert.certpath : CertPath;
import flint.java.security.cert.certpathparameters : CertPathParameters;
import flint.java.security.cert.certpathvalidatorresult : CertPathValidatorResult;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathValidator sha256:38004033caebb6cdff1553bf40c4dfa21c009b11ca127703acf488b569340ab4
/// A class for validating certification paths (also known as certificate chains). This class uses a provider-based
/// architecture. To create a `CertPathValidator`, call one of the static `getInstance` methods, passing in the
/// algorithm name of the `CertPathValidator` desired and optionally the name of the provider desired. Once a
/// `CertPathValidator` object has been created, it can be used to validate certification paths by calling the
/// `validate` method and passing it the `CertPath` to be validated and an algorithm-specific set of parameters. If
/// successful, the result is returned in an object that implements the `CertPathValidatorResult` interface. The
/// `getRevocationChecker` method allows an application to specify additional algorithm-specific parameters and options
/// used by the `CertPathValidator` when checking the revocation status of certificates. Here is an example
/// demonstrating how it is used with the PKIX algorithm: CertPathValidator cpv = CertPathValidator.getInstance("PKIX");
/// PKIXRevocationChecker rc = (PKIXRevocationChecker)cpv.getRevocationChecker();
/// rc.setOptions(EnumSet.of(Option.SOFT_FAIL)); params.addCertPathChecker(rc); CertPathValidatorResult cpvr =
/// cpv.validate(path, params); Every implementation of the Java platform is required to support the following standard
/// `CertPathValidator` algorithm: `PKIX` This algorithm is described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#certpathvalidator-algorithms"> CertPathValidator section</a> of
/// the Java Security Standard Algorithm Names Specification. Consult the release documentation for your implementation
/// to see if any other algorithms are supported. Concurrent Access The static methods of this class are guaranteed to
/// be thread-safe. Multiple threads may concurrently invoke the static methods defined in this class with no ill
/// effects. However, this is not true for the non-static methods defined by this class. Unless otherwise documented by
/// a specific provider, threads that need to access a single `CertPathValidator` instance concurrently should
/// synchronize amongst themselves and provide the necessary locking. Multiple threads each manipulating a different
/// `CertPathValidator` instance need not synchronize.
class CertPathValidator
{
    private enum string CPV_TYPE = "certpathvalidator.type";
    private CertPathValidatorSpi validatorSpi;
    private Provider provider;
    private string algorithm;

    /// Creates a `CertPathValidator` object of the given algorithm, and encapsulates the given provider implementation
    /// (SPI object) in it.
    protected this(CertPathValidatorSpi validatorSpi, Provider provider, string algorithm)
    {
        this.validatorSpi = validatorSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns a `CertPathValidator` object that implements the specified algorithm. This method traverses the list of
    /// registered security Providers, starting with the most preferred Provider. A new CertPathValidator object
    /// encapsulating the CertPathValidatorSpi implementation from the first Provider that supports the specified
    /// algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static CertPathValidator getInstance(string algorithm)
    {
        // port:body java.security.cert.CertPathValidator#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathValidator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathValidator, algorithm);
        throw new NoSuchAlgorithmException(algorithm ~ " CertPathValidator not available");
        // port:end-body
    }

    /// Returns a `CertPathValidator` object that implements the specified algorithm. A new CertPathValidator object
    /// encapsulating the CertPathValidatorSpi implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static CertPathValidator getInstance(string algorithm, string provider)
    {
        // port:body java.security.cert.CertPathValidator#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathValidator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathValidator, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns a `CertPathValidator` object that implements the specified algorithm. A new CertPathValidator object
    /// encapsulating the CertPathValidatorSpi implementation from the specified Provider object is returned. Note that
    /// the specified Provider object does not have to be registered in the provider list.
    static CertPathValidator getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.cert.CertPathValidator#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no CertPathValidator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.certPathValidator, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the `Provider` of this `CertPathValidator`.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the algorithm name of this `CertPathValidator`.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Validates the specified certification path using the specified algorithm parameter set. The `CertPath` specified
    /// must be of a type that is supported by the validation algorithm, otherwise an
    /// `InvalidAlgorithmParameterException` will be thrown. For example, a `CertPathValidator` that implements the PKIX
    /// algorithm validates `CertPath` objects of type X.509.
    final CertPathValidatorResult validate(CertPath certPath, CertPathParameters params)
    {
        // port:translated java.security.cert.CertPathValidator#validate(CertPath,CertPathParameters): B1 B3 B12 B22
        if (validatorSpi is null)
            throwNullPointerException();
        return validatorSpi.engineValidate(certPath, params);
    }

    /// Returns the default `CertPathValidator` type as specified by the `certpathvalidator.type` security property, or
    /// the string `"PKIX"` if no such property exists. The default `CertPathValidator` type can be used by applications
    /// that do not want to use a hard-coded type when calling one of the `getInstance` methods, and want to provide a
    /// default type in case a user does not specify its own. The default `CertPathValidator` type can be changed by
    /// setting the value of the `certpathvalidator.type` security property to the desired type.
    static string getDefaultType()
    {
        // port:body java.security.cert.CertPathValidator#getDefaultType()
        // Security.getProperty("certpathvalidator.type") is unset in Temurin's java.security; Flint has no security properties file.
        return "PKIX";
        // port:end-body
    }

    /// Returns a `CertPathChecker` that the encapsulated `CertPathValidatorSpi` implementation uses to check the
    /// revocation status of certificates. A PKIX implementation returns objects of type `PKIXRevocationChecker`. Each
    /// invocation of this method returns a new instance of `CertPathChecker`. The primary purpose of this method is to
    /// allow callers to specify additional input parameters and options specific to revocation checking. See the class
    /// description for an example.
    final CertPathChecker getRevocationChecker()
    {
        // port:translated java.security.cert.CertPathValidator#getRevocationChecker(): B1 B3 B12 B22
        if (validatorSpi is null)
            throwNullPointerException();
        return validatorSpi.engineGetRevocationChecker();
    }
}

@("port:oracle java.security.cert.CertPathValidator#getDefaultType()")
unittest
{
    assert(CertPathValidator.getDefaultType() == "PKIX");
}

@("port:oracle java.security.cert.CertPathValidator#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(CertPathValidator.getInstance("CertPathValidator"))));
}

@("port:oracle java.security.cert.CertPathValidator#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("rwx", cast(Provider) null))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathValidator.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathValidator.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathValidator.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(CertPathValidator.getInstance("CertPathValidator", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.cert.CertPathValidator#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance(" ", " "))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(CertPathValidator.getInstance("CertPathValidator", "CertPathValidator"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("a", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("0", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("123", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\U0001F600", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("abc", " "))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("0", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("-1", "abc"))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance(" ", ""))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("CertPathValidator", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("a", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\uFFFD", "a"))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("\u00E9t\u00E9", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("null algorithm name", " "))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("-1", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("-1", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance(" ", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("0", "CertPathValidator"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("123", "a"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("abc", "123"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\u00E9t\u00E9", " "))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("null algorithm name", "\U0001F600"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance(" ", "abc"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("ABC", "CertPathValidator"))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance(" ", ""))));
    assert(threw!IllegalArgumentException(collectException(CertPathValidator.getInstance("123", ""))));
    {
        auto thrown = collectException(CertPathValidator.getInstance("a-b", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("\u00E9t\u00E9", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(CertPathValidator.getInstance("null algorithm name", " "))));
}

@("port:oracle java.security.cert.CertPathValidator#getRevocationChecker()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "a").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "abc").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "ABC").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "a-b").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "rwx").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "rw-r--r--").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "0").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "123").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "-1").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, " ").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\U0001F600").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\uFFFD").getRevocationChecker());
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.cert.CertPathValidator#validate(CertPath,CertPathParameters)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "a").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "abc").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "ABC").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "a-b").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "rwx").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "rw-r--r--").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "0").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "123").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "-1").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, " ").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\U0001F600").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new CertPathValidator(cast(CertPathValidatorSpi) null,
                cast(Provider) null, "\uFFFD").validate(cast(CertPath) null, cast(CertPathParameters) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
