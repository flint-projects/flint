/*
 * Copyright (c) 1999, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/net/ssl/
// TrustManagerFactory.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.TrustManagerFactory`.
module flint.javax.net.ssl.trustmanagerfactory;

import flint.java.security.keystore : KeyStore;
import flint.javax.net.ssl.managerfactoryparameters : ManagerFactoryParameters;
import flint.java.security.provider : Provider;
import flint.javax.net.ssl.trustmanager : TrustManager;
import flint.javax.net.ssl.trustmanagerfactoryspi : TrustManagerFactorySpi;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.TrustManagerFactory sha256:1c8dc3c5f272835ff7f9f31a3af3d5ac996dd3d1742add2ec59dc12e9888959c
/// This class acts as a factory for trust managers based on a source of trust material. Each trust manager manages a
/// specific type of trust material for use by secure sockets. The trust material is based on a KeyStore and/or
/// provider-specific sources. Every implementation of the Java platform is required to support the following standard
/// `TrustManagerFactory` algorithm: `PKIX` This algorithm is described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#trustmanagerfactory-algorithms"> TrustManagerFactory section</a>
/// of the Java Security Standard Algorithm Names Specification. Consult the release documentation for your
/// implementation to see if any other algorithms are supported.
class TrustManagerFactory
{
    private Provider provider;
    private TrustManagerFactorySpi factorySpi;
    private string algorithm;

    /// Obtains the default TrustManagerFactory algorithm name. The default TrustManager can be changed at runtime by
    /// setting the value of the `ssl.TrustManagerFactory.algorithm` security property to the desired algorithm name.
    static string getDefaultAlgorithm()
    {
        // port:body javax.net.ssl.TrustManagerFactory#getDefaultAlgorithm()
        // Temurin's java.security sets ssl.TrustManagerFactory.algorithm=PKIX; Flint has no security properties file.
        return "PKIX";
        // port:end-body
    }

    /// Creates a TrustManagerFactory object.
    protected this(TrustManagerFactorySpi factorySpi, Provider provider, string algorithm)
    {
        this.factorySpi = factorySpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns the algorithm name of this TrustManagerFactory object. This is the same name that was specified in one
    /// of the getInstance calls that created this TrustManagerFactory object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a TrustManagerFactory object that acts as a factory for trust managers. This method traverses the list
    /// of registered security Providers, starting with the most preferred Provider. A new TrustManagerFactory object
    /// encapsulating the TrustManagerFactorySpi implementation from the first Provider that supports the specified
    /// algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static TrustManagerFactory getInstance(string algorithm)
    {
        // port:body javax.net.ssl.TrustManagerFactory#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no TrustManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.trustManagerFactory, algorithm);
        throw new NoSuchAlgorithmException(algorithm ~ " TrustManagerFactory not available");
        // port:end-body
    }

    /// Returns a TrustManagerFactory object that acts as a factory for trust managers. A new KeyManagerFactory object
    /// encapsulating the KeyManagerFactorySpi implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static TrustManagerFactory getInstance(string algorithm, string provider)
    {
        // port:body javax.net.ssl.TrustManagerFactory#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no TrustManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.trustManagerFactory, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns a TrustManagerFactory object that acts as a factory for trust managers. A new TrustManagerFactory object
    /// encapsulating the TrustManagerFactorySpi implementation from the specified Provider object is returned. Note
    /// that the specified Provider object does not have to be registered in the provider list.
    static TrustManagerFactory getInstance(string algorithm, Provider provider)
    {
        // port:body javax.net.ssl.TrustManagerFactory#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no TrustManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.trustManagerFactory, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the provider of this TrustManagerFactory object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Initializes this factory with a source of certificate authorities and related trust material. <P> The provider
    /// typically uses a KeyStore as a basis for making trust decisions. <P> For more flexible initialization, please
    /// see `init(ManagerFactoryParameters)`.
    final void init(KeyStore ks)
    {
        // port:body javax.net.ssl.TrustManagerFactory#init(KeyStore)
        // TrustManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : TrustManagerFactorySpi
        {
            static void call(TrustManagerFactorySpi spi, KeyStore ks)
            {
                spi.engineInit(ks);
            }
        }

        if (factorySpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(factorySpi, ks);
        // port:end-body
    }

    /// Initializes this factory with a source of provider-specific trust material. <P> In some cases, initialization
    /// parameters other than a keystore may be needed by a provider. Users of that particular provider are expected to
    /// pass an implementation of the appropriate <CODE>ManagerFactoryParameters</CODE> as defined by the provider. The
    /// provider can then call the specified methods in the <CODE>ManagerFactoryParameters</CODE> implementation to
    /// obtain the needed information.
    final void init(ManagerFactoryParameters spec)
    {
        // port:body javax.net.ssl.TrustManagerFactory#init(ManagerFactoryParameters)
        // TrustManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : TrustManagerFactorySpi
        {
            static void call(TrustManagerFactorySpi spi, ManagerFactoryParameters spec)
            {
                spi.engineInit(spec);
            }
        }

        if (factorySpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(factorySpi, spec);
        // port:end-body
    }

    /// Returns one trust manager for each type of trust material.
    final TrustManager[] getTrustManagers()
    {
        // port:body javax.net.ssl.TrustManagerFactory#getTrustManagers()
        // TrustManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : TrustManagerFactorySpi
        {
            static TrustManager[] call(TrustManagerFactorySpi spi)
            {
                return spi.engineGetTrustManagers();
            }
        }

        if (factorySpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(factorySpi);
        // port:end-body
    }
}

@("port:oracle javax.net.ssl.TrustManagerFactory#getDefaultAlgorithm()")
unittest
{
    assert(TrustManagerFactory.getDefaultAlgorithm() == "PKIX");
}

@("port:oracle javax.net.ssl.TrustManagerFactory#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(TrustManagerFactory.getInstance("TrustManagerFactory"))));
}

@("port:oracle javax.net.ssl.TrustManagerFactory#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("a", cast(Provider) null))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("abc", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("ABC", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("a-b", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("rwx", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("0", cast(Provider) null))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("123", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("-1", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("TrustManagerFactory", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.net.ssl.TrustManagerFactory#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance(" ", " "))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\U0001F600", "\U0001F600"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("TrustManagerFactory", "TrustManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("ABC", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a", " "))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("", "0"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("123", "-1"))));
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("rwx", ""))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("abc", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("0", "a"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance(" ", "\uFFFD"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("abc", "TrustManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a", "\U0001F600"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\u00E9t\u00E9", "TrustManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "-1"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a", "abc"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("a-b", "0"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("ABC", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("rwx", "ABC"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("0", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "a"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("ABC", "TrustManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("123", "\uFFFD"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("\U0001F600", "TrustManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("123", "a"))));
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("-1", ""))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "\u00E9t\u00E9"))));
    assert(threw!IllegalArgumentException(collectException(TrustManagerFactory.getInstance("\uFFFD", ""))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("-1", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\uFFFD", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("rwx", "rwx"))));
    {
        auto thrown = collectException(TrustManagerFactory.getInstance("a", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(TrustManagerFactory.getInstance("\u00E9t\u00E9", "ABC"))));
}

@("port:oracle javax.net.ssl.TrustManagerFactory#init(KeyStore)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "a").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "abc").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "ABC").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "a-b").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "rwx").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "0").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "123").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "-1").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, " ").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\U0001F600").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\uFFFD").init(cast(KeyStore) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.net.ssl.TrustManagerFactory#init(ManagerFactoryParameters)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "a").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "abc").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "ABC").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "a-b").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "rwx").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "0").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "123").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "-1").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, " ").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\U0001F600").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new TrustManagerFactory(cast(TrustManagerFactorySpi) null,
                cast(Provider) null, "\uFFFD").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
