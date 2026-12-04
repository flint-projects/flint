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
// KeyManagerFactory.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.KeyManagerFactory`.
module flint.javax.net.ssl.keymanagerfactory;

import flint.javax.net.ssl.keymanager : KeyManager;
import flint.javax.net.ssl.keymanagerfactoryspi : KeyManagerFactorySpi;
import flint.java.security.keystore : KeyStore;
import flint.javax.net.ssl.managerfactoryparameters : ManagerFactoryParameters;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.KeyManagerFactory sha256:9e430508c2876b042c4a07f16e24cac1780dcb516c50ce760fcba177ec9f92be
/// This class acts as a factory for key managers based on a source of key material. Each key manager manages a specific
/// type of key material for use by secure sockets. The key material is based on a KeyStore and/or provider specific
/// sources.
class KeyManagerFactory
{
    private Provider provider;
    private KeyManagerFactorySpi factorySpi;
    private string algorithm;

    /// Obtains the default KeyManagerFactory algorithm name. The default algorithm can be changed at runtime by setting
    /// the value of the `ssl.KeyManagerFactory.algorithm` security property to the desired algorithm name.
    static string getDefaultAlgorithm()
    {
        // port:body javax.net.ssl.KeyManagerFactory#getDefaultAlgorithm()
        // Temurin's java.security sets ssl.KeyManagerFactory.algorithm=SunX509; Flint has no security properties file.
        return "SunX509";
        // port:end-body
    }

    /// Creates a KeyManagerFactory object.
    protected this(KeyManagerFactorySpi factorySpi, Provider provider, string algorithm)
    {
        this.factorySpi = factorySpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// Returns the algorithm name of this KeyManagerFactory object. This is the same name that was specified in one of
    /// the getInstance calls that created this KeyManagerFactory object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a KeyManagerFactory object that acts as a factory for key managers. This method traverses the list of
    /// registered security Providers, starting with the most preferred Provider. A new KeyManagerFactory object
    /// encapsulating the KeyManagerFactorySpi implementation from the first Provider that supports the specified
    /// algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static KeyManagerFactory getInstance(string algorithm)
    {
        // port:body javax.net.ssl.KeyManagerFactory#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no KeyManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.keyManagerFactory, algorithm);
        throw new NoSuchAlgorithmException(algorithm ~ " KeyManagerFactory not available");
        // port:end-body
    }

    /// Returns a KeyManagerFactory object that acts as a factory for key managers. A new KeyManagerFactory object
    /// encapsulating the KeyManagerFactorySpi implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static KeyManagerFactory getInstance(string algorithm, string provider)
    {
        // port:body javax.net.ssl.KeyManagerFactory#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no KeyManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.keyManagerFactory, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
        // port:end-body
    }

    /// Returns a KeyManagerFactory object that acts as a factory for key managers. A new KeyManagerFactory object
    /// encapsulating the KeyManagerFactorySpi implementation from the specified Provider object is returned. Note that
    /// the specified Provider object does not have to be registered in the provider list.
    static KeyManagerFactory getInstance(string algorithm, Provider provider)
    {
        // port:body javax.net.ssl.KeyManagerFactory#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The pinned OpenSSL backs no KeyManagerFactory service yet: the build-time table lists none, so this throws Java's
        // NoSuchAlgorithmException (or NoSuchProviderException) before an implementation would be constructed.
        getService(ServiceType.keyManagerFactory, algorithm, provider);
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
        // port:end-body
    }

    /// Returns the provider of this KeyManagerFactory object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Initializes this factory with a source of key material. <P> The provider typically uses a KeyStore for obtaining
    /// key material for use during secure socket negotiations. The KeyStore is generally password-protected. <P> For
    /// more flexible initialization, please see `init(ManagerFactoryParameters)`.
    final void init(KeyStore ks, wchar[] password)
    {
        // port:body javax.net.ssl.KeyManagerFactory#init(KeyStore,char[])
        // KeyManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : KeyManagerFactorySpi
        {
            static void call(KeyManagerFactorySpi spi, KeyStore ks, wchar[] password)
            {
                spi.engineInit(ks, password);
            }
        }

        if (factorySpi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(factorySpi, ks, password);
        // port:end-body
    }

    /// Initializes this factory with a source of provider-specific key material. <P> In some cases, initialization
    /// parameters other than a keystore and password may be needed by a provider. Users of that particular provider are
    /// expected to pass an implementation of the appropriate <CODE>ManagerFactoryParameters</CODE> as defined by the
    /// provider. The provider can then call the specified methods in the <CODE>ManagerFactoryParameters</CODE>
    /// implementation to obtain the needed information.
    final void init(ManagerFactoryParameters spec)
    {
        // port:body javax.net.ssl.KeyManagerFactory#init(ManagerFactoryParameters)
        // KeyManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : KeyManagerFactorySpi
        {
            static void call(KeyManagerFactorySpi spi, ManagerFactoryParameters spec)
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

    /// Returns one key manager for each type of key material.
    final KeyManager[] getKeyManagers()
    {
        // port:body javax.net.ssl.KeyManagerFactory#getKeyManagers()
        // KeyManagerFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static member
        // reaches them, as Java's package does.
        static abstract class Access : KeyManagerFactorySpi
        {
            static KeyManager[] call(KeyManagerFactorySpi spi)
            {
                return spi.engineGetKeyManagers();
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

@("port:oracle javax.net.ssl.KeyManagerFactory#getDefaultAlgorithm()")
unittest
{
    assert(KeyManagerFactory.getDefaultAlgorithm() == "SunX509");
}

@("port:oracle javax.net.ssl.KeyManagerFactory#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyManagerFactory.getInstance("KeyManagerFactory"))));
}

@("port:oracle javax.net.ssl.KeyManagerFactory#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("rwx", cast(Provider) null))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("\uFFFD", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("KeyManagerFactory", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.net.ssl.KeyManagerFactory#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance(" ", " "))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("KeyManagerFactory", "KeyManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("ABC", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("null algorithm name", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", "a-b"))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("null algorithm name", "KeyManagerFactory"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("a-b", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("\u00E9t\u00E9", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", "KeyManagerFactory"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("0", "null algorithm name"))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("null algorithm name", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("-1", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("123", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("\U0001F600", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("-1", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance(" ", "123"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("123", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("abc", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance(" ", "\U0001F600"))));
    assert(threw!IllegalArgumentException(collectException(KeyManagerFactory.getInstance("a-b", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("KeyManagerFactory", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("a", " "))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("null algorithm name", "rwx"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("KeyManagerFactory", "rwx"))));
    {
        auto thrown = collectException(KeyManagerFactory.getInstance("rwx", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("null algorithm name", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("rw-r--r--", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyManagerFactory.getInstance("123", "abc"))));
}

@("port:oracle javax.net.ssl.KeyManagerFactory#init(ManagerFactoryParameters)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "a").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "abc").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "ABC").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "a-b").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "rwx").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "0").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "123").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "-1").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, " ").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "\U0001F600").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyManagerFactory(cast(KeyManagerFactorySpi) null,
                cast(Provider) null, "\uFFFD").init(cast(ManagerFactoryParameters) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
