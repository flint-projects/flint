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
// AlgorithmParameterGenerator.java
// Modified by the Flint authors.

/// The Java type `java.security.AlgorithmParameterGenerator`.
module flint.java.security.algorithmparametergenerator;

import flint.java.security.algorithmparametergeneratorspi : AlgorithmParameterGeneratorSpi;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.provider : Provider;
import flint.java.security.securerandom : SecureRandom;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.AlgorithmParameterGenerator sha256:98e1c4b5874a5de597bcc06140c5495ed4aef17ea4c1eb88603b858af9237de6
/// The `AlgorithmParameterGenerator` class is used to generate a set of parameters to be used with a certain algorithm.
/// Parameter generators are constructed using the `getInstance` factory methods (static methods that return instances
/// of a given class). <P>The object that will generate the parameters can be initialized in two different ways: in an
/// algorithm-independent manner, or in an algorithm-specific manner: The algorithm-independent approach uses the fact
/// that all parameter generators share the concept of a "size" and a source of randomness. The measure of size is
/// universally shared by all algorithm parameters, though it is interpreted differently for different algorithms. For
/// example, in the case of parameters for the DSA algorithm, "size" corresponds to the size of the prime modulus (in
/// bits). When using this approach, algorithm-specific parameter generation values - if any - default to some standard
/// values, unless they can be derived from the specified size. The other approach initializes a parameter generator
/// object using algorithm-specific semantics, which are represented by a set of algorithm-specific parameter generation
/// values. To generate Diffie-Hellman system parameters, for example, the parameter generation values usually consist
/// of the size of the prime modulus and the size of the random exponent, both specified in number of bits. <P>In case
/// the client does not explicitly initialize the `AlgorithmParameterGenerator` (via a call to an `init` method), each
/// provider must supply (and document) a default initialization. See the Keysize Restriction sections of the {@extLink
/// security_guide_jdk_providers JDK Providers} document for information on the AlgorithmParameterGenerator defaults
/// used by JDK providers. However, note that defaults may vary across different providers. Additionally, the default
/// value for a provider may change in a future version. Therefore, it is recommended to explicitly initialize the
/// `AlgorithmParameterGenerator` instead of relying on provider-specific defaults. Every implementation of the Java
/// platform is required to support the following standard `AlgorithmParameterGenerator` algorithms and keysizes in
/// parentheses: `DiffieHellman` (1024, 2048) `DSA` (1024, 2048) These algorithms are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#algorithmparametergenerator-algorithms">
/// AlgorithmParameterGenerator section</a> of the Java Security Standard Algorithm Names Specification. Consult the
/// release documentation for your implementation to see if any other algorithms are supported.
class AlgorithmParameterGenerator
{
    private Provider provider;
    private AlgorithmParameterGeneratorSpi paramGenSpi;
    private string algorithm;

    /// Creates an `AlgorithmParameterGenerator` object.
    protected this(AlgorithmParameterGeneratorSpi paramGenSpi, Provider provider, string algorithm)
    {
        this.paramGenSpi = paramGenSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns the standard name of the algorithm this parameter generator is associated with.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns an `AlgorithmParameterGenerator` object for generating a set of parameters to be used with the specified
    /// algorithm. This method traverses the list of registered security providers, starting with the most preferred
    /// provider. A new `AlgorithmParameterGenerator` object encapsulating the `AlgorithmParameterGeneratorSpi`
    /// implementation from the first provider that supports the specified algorithm is returned. Note that the list of
    /// registered providers may be retrieved via the `Security.getProviders()` method.
    static AlgorithmParameterGenerator getInstance(string algorithm)
    {
        // port:body java.security.AlgorithmParameterGenerator#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no AlgorithmParameterGenerator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.algorithmParameterGenerator, algorithm);
        throw new NoSuchAlgorithmException(algorithm ~ " AlgorithmParameterGenerator not available");
        // port:end-body
    }

    /// Returns an `AlgorithmParameterGenerator` object for generating a set of parameters to be used with the specified
    /// algorithm. A new `AlgorithmParameterGenerator` object encapsulating the `AlgorithmParameterGeneratorSpi`
    /// implementation from the specified provider is returned. The specified provider must be registered in the
    /// security provider list. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static AlgorithmParameterGenerator getInstance(string algorithm, string provider)
    {
        // port:body java.security.AlgorithmParameterGenerator#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no AlgorithmParameterGenerator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.algorithmParameterGenerator, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns an `AlgorithmParameterGenerator` object for generating a set of parameters to be used with the specified
    /// algorithm. A new `AlgorithmParameterGenerator` object encapsulating the `AlgorithmParameterGeneratorSpi`
    /// implementation from the specified provider is returned. Note that the specified provider does not have to be
    /// registered in the provider list.
    static AlgorithmParameterGenerator getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.AlgorithmParameterGenerator#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no AlgorithmParameterGenerator service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.algorithmParameterGenerator, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the provider of this algorithm parameter generator object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Initializes this parameter generator for a certain size. To create the parameters, the `SecureRandom`
    /// implementation of the highest-priority installed provider is used as the source of randomness. (If none of the
    /// installed providers supply an implementation of `SecureRandom`, a system-provided source of randomness is used.)
    final void init(int size)
    {
        // port:body java.security.AlgorithmParameterGenerator#init(int)
        init(size, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes this parameter generator for a certain size and source of randomness.
    final void init(int size, SecureRandom random)
    {
        // port:body java.security.AlgorithmParameterGenerator#init(int,SecureRandom)
        // AlgorithmParameterGeneratorSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParameterGeneratorSpi
        {
            static void call(AlgorithmParameterGeneratorSpi spi, int size, SecureRandom random)
            {
                spi.engineInit(size, random);
            }
        }

        if (paramGenSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(paramGenSpi, size, random);
        // port:end-body
    }

    /// Initializes this parameter generator with a set of algorithm-specific parameter generation values. To generate
    /// the parameters, the `SecureRandom` implementation of the highest-priority installed provider is used as the
    /// source of randomness. (If none of the installed providers supply an implementation of `SecureRandom`, a
    /// system-provided source of randomness is used.)
    final void init(AlgorithmParameterSpec genParamSpec)
    {
        // port:body java.security.AlgorithmParameterGenerator#init(AlgorithmParameterSpec)
        init(genParamSpec, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes this parameter generator with a set of algorithm-specific parameter generation values.
    final void init(AlgorithmParameterSpec genParamSpec, SecureRandom random)
    {
        // port:body java.security.AlgorithmParameterGenerator#init(AlgorithmParameterSpec,SecureRandom)
        // AlgorithmParameterGeneratorSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParameterGeneratorSpi
        {
            static void call(AlgorithmParameterGeneratorSpi spi, AlgorithmParameterSpec genParamSpec,
                    SecureRandom random)
            {
                spi.engineInit(genParamSpec, random);
            }
        }

        if (paramGenSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(paramGenSpi, genParamSpec, random);
        // port:end-body
    }

    /// Generates the parameters.
    final AlgorithmParameters generateParameters()
    {
        // port:body java.security.AlgorithmParameterGenerator#generateParameters()
        // AlgorithmParameterGeneratorSpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : AlgorithmParameterGeneratorSpi
        {
            static AlgorithmParameters call(AlgorithmParameterGeneratorSpi spi)
            {
                return spi.engineGenerateParameters();
            }
        }

        if (paramGenSpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(paramGenSpi);
        // port:end-body
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#generateParameters()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").generateParameters());
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance("\uFFFD"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("null algorithm name"));
        assert(threw!NoSuchAlgorithmException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("AlgorithmParameterGenerator"));
        assert(threw!NoSuchAlgorithmException(thrown));
    }
    assert(threw!NoSuchAlgorithmException(collectException(AlgorithmParameterGenerator.getInstance(" not found"))));
}

@("port:oracle java.security.AlgorithmParameterGenerator#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto a1 = "";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "a";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "abc";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "ABC";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "a-b";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "rwx";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "rw-r--r--";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "0";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "123";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "-1";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = " ";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "\u00E9t\u00E9";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "\U0001F600";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "\uFFFD";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "null algorithm name";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "missing provider";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto a1 = "AlgorithmParameterGenerator";
        auto a2 = cast(Provider) null;
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance(a1, a2));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(AlgorithmParameterGenerator.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("rwx", "rwx"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("rw-r--r--", "rw-r--r--"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance(" ", " "))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\U0001F600", "\U0001F600"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\uFFFD", "\uFFFD"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("null algorithm name",
                "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("missing provider", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("AlgorithmParameterGenerator",
                "AlgorithmParameterGenerator"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("a-b", "AlgorithmParameterGenerator"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("ABC", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("a-b", "0"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("rwx", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("ABC", " "))));
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameterGenerator.getInstance("0", ""))));
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("rwx", "rwx"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\u00E9t\u00E9", ""));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("null algorithm name", "123"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("rwx", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance(" ", "rw-r--r--"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("-1", "AlgorithmParameterGenerator"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("a-b", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("missing provider", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\U0001F600",
                "AlgorithmParameterGenerator"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("null algorithm name", "\uFFFD"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameterGenerator.getInstance("\U0001F600", ""))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\U0001F600", "ABC"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("abc", "ABC"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("missing provider", "abc"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\u00E9t\u00E9", "-1"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(AlgorithmParameterGenerator.getInstance("a-b", ""))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\u00E9t\u00E9", "ABC"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("missing provider", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("a", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("\U0001F600", "abc"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("AlgorithmParameterGenerator", "ABC"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("0", "123"))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("missing provider", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(AlgorithmParameterGenerator.getInstance("a", " "))));
    {
        auto thrown = collectException(AlgorithmParameterGenerator.getInstance("123", "missing provider"));
        assert(threw!NoSuchProviderException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#init(AlgorithmParameterSpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#init(AlgorithmParameterSpec,SecureRandom)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 2 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "rw-r--r--").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#init(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(0));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init((-1)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(2));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(3));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(7));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(10));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(31));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(32));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").init(63));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").init(64));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(100));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init((-100)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(255));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(256));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(1000));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init(65_535));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(65_536));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(2_147_483_647));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(int.min));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(2_147_483_646));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init((-2_147_483_647)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(305_419_896));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").init((-305_419_896)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(32));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init((-305_419_896)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(2));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(2_147_483_646));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(10));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").init(2_147_483_646));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(2_147_483_646));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(int.min));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init(1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(7));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(7));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init((-100)));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(65_535));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(256));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(2_147_483_646));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(3));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "0").init(10));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(65_536));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rwx").init(3));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(63));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(1000));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(1000));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(3));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(31));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.AlgorithmParameterGenerator#init(int,SecureRandom)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(0, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init((-1), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(3, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(10, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(32, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, " ").init(64, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init((-100), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(256, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init(65_535, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a-b").init(2_147_483_647, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(2_147_483_646, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "123").init(305_419_896, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(63, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "a").init(10, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "abc").init((-2_147_483_647), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(256, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "ABC").init(256, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(32, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(63, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "").init(100, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "-1").init(1000, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(0, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init((-305_419_896), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(3, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a").init(1, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(2, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(7, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "0").init(31, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "-1").init(63, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(100, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a").init(1000, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(65_536, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(int.min, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "0").init((-2_147_483_647), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "-1").init((-305_419_896), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "abc").init(0, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a").init((-305_419_896), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(2_147_483_647, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(int.min, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(int.min, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "ABC").init((-100), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(2_147_483_646, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(10, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(0, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(63, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(2, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "0").init((-2_147_483_647), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new AlgorithmParameterGenerator(cast(AlgorithmParameterGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(255, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
    }
}
// port:end
