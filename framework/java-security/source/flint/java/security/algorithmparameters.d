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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// AlgorithmParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.AlgorithmParameters`.
module flint.java.security.algorithmparameters;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparametersspi : AlgorithmParametersSpi;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.spec.invalidparameterspecexception : InvalidParameterSpecException;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.io.ioexception : IOException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.AlgorithmParameters sha256:7c6cb7bfff690a0dad850c4dcd2b70c9829644c2fe84e274d405845ef9edb2f2
/// This class is used as an opaque representation of cryptographic parameters. An `AlgorithmParameters` object for
/// managing the parameters for a particular algorithm can be obtained by calling one of the `getInstance` factory
/// methods (static methods that return instances of a given class). Once an `AlgorithmParameters` object is obtained,
/// it must be initialized via a call to `init`, using an appropriate parameter specification or parameter encoding. A
/// transparent parameter specification is obtained from an `AlgorithmParameters` object via a call to
/// `getParameterSpec`, and a byte encoding of the parameters is obtained via a call to `getEncoded`. Every
/// implementation of the Java platform is required to support the following standard `AlgorithmParameters` algorithms:
/// `AES` `DESede` `DiffieHellman` `DSA` These algorithms are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#algorithmparameters-algorithms"> AlgorithmParameters section</a>
/// of the Java Security Standard Algorithm Names Specification. Consult the release documentation for your
/// implementation to see if any other algorithms are supported.
class AlgorithmParameters
{
    private Provider provider;
    private AlgorithmParametersSpi paramSpi;
    private string algorithm;
    private bool initialized = false;

    /// Creates an `AlgorithmParameters` object.
    protected this(AlgorithmParametersSpi paramSpi, Provider provider, string algorithm)
    {
        this.paramSpi = paramSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns the name of the algorithm associated with this parameter object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a parameter object for the specified algorithm. This method traverses the list of registered security
    /// providers, starting with the most preferred provider. A new `AlgorithmParameters` object encapsulating the
    /// `AlgorithmParametersSpi` implementation from the first provider that supports the specified algorithm is
    /// returned. Note that the list of registered providers may be retrieved via the `Security.getProviders()` method.
    /// The returned parameter object must be initialized via a call to `init`, using an appropriate parameter
    /// specification or parameter encoding.
    static AlgorithmParameters getInstance(string algorithm)
    {
        // port:body java.security.AlgorithmParameters#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.parameters : newParametersSpi;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The table's rows are SunJCE's cipher parameters, which flint:java-crypto implements and a composition
        // root registers (D-JDK-19); unregistered, none exists, as for a missing row.
        auto service = getService(ServiceType.algorithmParameters, algorithm);
        auto spi = newParametersSpi(service.entry);
        if (spi is null)
            throw new NoSuchAlgorithmException(algorithm ~ " AlgorithmParameters not available");
        return new AlgorithmParameters(spi, service.provider, algorithm);
        // port:end-body
    }

    /// Returns a parameter object for the specified algorithm. A new `AlgorithmParameters` object encapsulating the
    /// `AlgorithmParametersSpi` implementation from the specified provider is returned. The specified provider must be
    /// registered in the security provider list. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method. The returned parameter object must be initialized via a call to `init`, using
    /// an appropriate parameter specification or parameter encoding.
    static AlgorithmParameters getInstance(string algorithm, string provider)
    {
        // port:body java.security.AlgorithmParameters#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.parameters : newParametersSpi;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The table's rows are SunJCE's cipher parameters, which flint:java-crypto implements and a composition
        // root registers (D-JDK-19); unregistered, none exists, as for a missing row.
        auto service = getService(ServiceType.algorithmParameters, algorithm, provider);
        auto spi = newParametersSpi(service.entry);
        if (spi is null)
            throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        return new AlgorithmParameters(spi, service.provider, algorithm);
        // port:end-body
    }

    /// Returns a parameter object for the specified algorithm. A new `AlgorithmParameters` object encapsulating the
    /// `AlgorithmParametersSpi` implementation from the specified provider is returned. Note that the specified
    /// provider does not have to be registered in the provider list. The returned parameter object must be initialized
    /// via a call to `init`, using an appropriate parameter specification or parameter encoding.
    static AlgorithmParameters getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.AlgorithmParameters#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.parameters : newParametersSpi;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The table's rows are SunJCE's cipher parameters, which flint:java-crypto implements and a composition
        // root registers (D-JDK-19); unregistered, none exists, as for a missing row.
        auto service = getService(ServiceType.algorithmParameters, algorithm, provider);
        auto spi = newParametersSpi(service.entry);
        const name = provider.getName();
        if (spi is null)
            throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ name);
        return new AlgorithmParameters(spi, service.provider, algorithm);
        // port:end-body
    }

    /// Returns the provider of this parameter object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Initializes this parameter object using the parameters specified in `paramSpec`.
    final void init(AlgorithmParameterSpec paramSpec)
    {
        // port:body java.security.AlgorithmParameters#init(AlgorithmParameterSpec)
        // AlgorithmParametersSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParametersSpi
        {
            static void call(AlgorithmParametersSpi spi, AlgorithmParameterSpec paramSpec)
            {
                spi.engineInit(paramSpec);
            }
        }

        if (this.initialized)
            throw new InvalidParameterSpecException("already initialized");
        if (paramSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(paramSpi, paramSpec);
        this.initialized = true;
        // port:end-body
    }

    /// Imports the specified parameters and decodes them according to the primary decoding format for parameters. The
    /// primary decoding format for parameters is ASN.1, if an ASN.1 specification for this type of parameters exists.
    final void init(byte[] params)
    {
        // port:translated java.security.AlgorithmParameters#init(byte[]): B2 B3 B7 B9 B11 B12 B22
        if (initialized)
            throw new IOException("already initialized");
        if (paramSpi is null)
            throwNullPointerException();
        AlgorithmParametersSpiAccess.engineInit(paramSpi, params);
        initialized = true;
    }

    /// Imports the parameters from `params` and decodes them according to the specified decoding scheme. If `format` is
    /// `null`, the primary decoding format for parameters is used. The primary decoding format is ASN.1, if an ASN.1
    /// specification for these parameters exists.
    final void init(byte[] params, string format)
    {
        // port:translated java.security.AlgorithmParameters#init(byte[],String): B2 B3 B7 B9 B11 B12 B22
        if (initialized)
            throw new IOException("already initialized");
        if (paramSpi is null)
            throwNullPointerException();
        AlgorithmParametersSpiAccess.engineInit(paramSpi, params, format);
        initialized = true;
    }

    /// Returns the parameters in their primary encoding format. The primary encoding format for parameters is ASN.1, if
    /// an ASN.1 specification for this type of parameters exists.
    final byte[] getEncoded()
    {
        // port:body java.security.AlgorithmParameters#getEncoded()
        // AlgorithmParametersSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParametersSpi
        {
            static byte[] call(AlgorithmParametersSpi spi)
            {
                return spi.engineGetEncoded();
            }
        }

        if (!this.initialized)
            throw new IOException("not initialized");
        if (paramSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(paramSpi);
        // port:end-body
    }

    /// Returns the parameters encoded in the specified scheme. If `format` is `null`, the primary encoding format for
    /// parameters is used. The primary encoding format is ASN.1, if an ASN.1 specification for these parameters exists.
    final byte[] getEncoded(string format)
    {
        // port:body java.security.AlgorithmParameters#getEncoded(String)
        // AlgorithmParametersSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParametersSpi
        {
            static byte[] call(AlgorithmParametersSpi spi, string format)
            {
                return spi.engineGetEncoded(format);
            }
        }

        if (!this.initialized)
            throw new IOException("not initialized");
        if (paramSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(paramSpi, format);
        // port:end-body
    }

    /// Returns a formatted string describing the parameters.
    override final string toString()
    {
        // port:body java.security.AlgorithmParameters#toString()
        // AlgorithmParametersSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParametersSpi
        {
            static string call(AlgorithmParametersSpi spi)
            {
                return spi.engineToString();
            }
        }

        if (!this.initialized)
            return null;
        if (paramSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(paramSpi);
        // port:end-body
    }

    // port:pending java.security.AlgorithmParameters#getParameterSpec(Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)
}

/// R28: Java's same-package access to `AlgorithmParametersSpi`'s protected members, which D's protected doesn't give this module.
private abstract class AlgorithmParametersSpiAccess : AlgorithmParametersSpi
{
    @disable this();

    static void engineInit(AlgorithmParametersSpi target, byte[] a0)
    {
        target.engineInit(a0);
    }

    static void engineInit(AlgorithmParametersSpi target, byte[] a0, string a1)
    {
        target.engineInit(a0, a1);
    }
}

@("port:oracle java.security.AlgorithmParameters#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance("AlgorithmParameters"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameters.getInstance(" not found"))));
}

@("port:oracle java.security.AlgorithmParameters#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance("a", cast(Provider) null))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("abc", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("ABC", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("a-b", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("rwx", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance("0", cast(Provider) null))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("123", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("-1", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("missing provider", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("AlgorithmParameters", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameters#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance(" ", " "))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\U0001F600", "\U0001F600"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("missing provider", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("AlgorithmParameters", "AlgorithmParameters"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameters.getInstance("0", ""))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("-1", "abc"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("AlgorithmParameters", ""));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("ABC", "a"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("a-b", "AlgorithmParameters"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("rw-r--r--", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("rw-r--r--", "\U0001F600"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9", "AlgorithmParameters"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("123", "\uFFFD"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("null algorithm name", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("a-b", " "))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance(" ", "AlgorithmParameters"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("ABC", "a"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance(" ", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("a-b", "0"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("\u00E9t\u00E9", " "))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("", " "))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("missing provider", "abc"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("missing provider", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("-1", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("0", "ABC"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("missing provider", "\U0001F600"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("AlgorithmParameters", "123"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("a", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("0", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("\U0001F600", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("rwx", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameters.getInstance("-1", "a-b"))));
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("AlgorithmParameters", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameters.getInstance("rw-r--r--", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameters#init(AlgorithmParameterSpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameters(cast(AlgorithmParametersSpi) null,
                cast(Provider) null, "already initialized").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameters#toString()")
unittest
{
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "a").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "abc").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "ABC").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "a-b").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "rwx").toString() is null);
    {
        auto c1 = cast(AlgorithmParametersSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rw-r--r--";
        auto receiver = new AlgorithmParameters(c1, c2, c3);
        auto got = receiver.toString();
        assert(got is null);
    }
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "0").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "123").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, "-1").toString() is null);
    assert(new AlgorithmParameters(cast(AlgorithmParametersSpi) null, cast(Provider) null, " ").toString() is null);
    {
        auto c1 = cast(AlgorithmParametersSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\u00E9t\u00E9";
        auto receiver = new AlgorithmParameters(c1, c2, c3);
        auto got = receiver.toString();
        assert(got is null);
    }
    {
        auto c1 = cast(AlgorithmParametersSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\U0001F600";
        auto receiver = new AlgorithmParameters(c1, c2, c3);
        auto got = receiver.toString();
        assert(got is null);
    }
    {
        auto c1 = cast(AlgorithmParametersSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\uFFFD";
        auto receiver = new AlgorithmParameters(c1, c2, c3);
        auto got = receiver.toString();
        assert(got is null);
    }
}
// port:end
