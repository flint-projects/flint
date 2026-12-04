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
// KeyFactory.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyFactory`.
module flint.java.security.keyfactory;

import flint.java.security.key : Key;
import flint.java.security.keyfactoryspi : KeyFactorySpi;
import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.provider : Provider;
import flint.java.security.provider : ProviderService;
import flint.java.security.publickey : PublicKey;
import flint.engine.aot.any : Any;
import flint.java.util.iterator : Iterator;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyFactory sha256:11b4ebe9c94e681053f3186455675a4daf921e18a42c466d32cbbe04180c0058
/// Key factories are used to convert <I>keys</I> (opaque cryptographic keys of type `Key`) into <I>key
/// specifications</I> (transparent representations of the underlying key material), and vice versa. <P> Key factories
/// are bidirectional. That is, they allow you to build an opaque key object from a given key specification (key
/// material), or to retrieve the underlying key material of a key object in a suitable format. <P> Multiple compatible
/// key specifications may exist for the same key. For example, a DSA public key may be specified using
/// `DSAPublicKeySpec` or `X509EncodedKeySpec`. A key factory can be used to translate between compatible key
/// specifications. <P> The following is an example of how to use a key factory in order to instantiate a DSA public key
/// from its encoding. Assume Alice has received a digital signature from Bob. Bob also sent her his public key (in
/// encoded format) to verify his signature. Alice then performs the following actions: X509EncodedKeySpec bobPubKeySpec
/// = new X509EncodedKeySpec(bobEncodedPubKey); KeyFactory keyFactory = KeyFactory.getInstance("DSA"); PublicKey
/// bobPubKey = keyFactory.generatePublic(bobPubKeySpec); Signature sig = Signature.getInstance("DSA");
/// sig.initVerify(bobPubKey); sig.update(data); sig.verify(signature); Every implementation of the Java platform is
/// required to support the following standard `KeyFactory` algorithms: `DiffieHellman` `DSA` `RSA` These algorithms are
/// described in the <a href= "{@docRoot}/../specs/security/standard-names.html#keyfactory-algorithms"> KeyFactory
/// section</a> of the Java Security Standard Algorithm Names Specification. Consult the release documentation for your
/// implementation to see if any other algorithms are supported.
class KeyFactory
{
    private string algorithm;
    private Provider provider;
    private KeyFactorySpi spi;
    private Any lock;
    private Iterator!ProviderService serviceIterator;

    /// Creates a `KeyFactory` object.
    protected this(KeyFactorySpi keyFacSpi, Provider provider, string algorithm)
    {
        // port:body java.security.KeyFactory#<init>(KeyFactorySpi,Provider,String)
        this.spi = keyFacSpi;
        this.provider = provider;
        this.algorithm = algorithm;
        // port:end-body
    }

    private this(string algorithm)
    {
        // port:body java.security.KeyFactory#<init>(String)
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.keyfactories : EngineKeyFactorySpi;

        // One service per name in the build-time table: no provider failover (serviceIterator stays null).
        this.algorithm = algorithm;
        auto service = getService(ServiceType.keyFactory, algorithm);
        this.spi = new EngineKeyFactorySpi(service.entry);
        this.provider = service.provider;
        // port:end-body
    }

    /// Returns a `KeyFactory` object that converts public/private keys of the specified algorithm. This method
    /// traverses the list of registered security providers, starting with the most preferred provider. A new
    /// `KeyFactory` object encapsulating the `KeyFactorySpi` implementation from the first provider that supports the
    /// specified algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static KeyFactory getInstance(string algorithm)
    {
        // port:body java.security.KeyFactory#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return new KeyFactory(algorithm);
        // port:end-body
    }

    /// Returns a `KeyFactory` object that converts public/private keys of the specified algorithm. A new `KeyFactory`
    /// object encapsulating the `KeyFactorySpi` implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static KeyFactory getInstance(string algorithm, string provider)
    {
        // port:body java.security.KeyFactory#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.keyfactories : EngineKeyFactorySpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyFactory, algorithm, provider);
        return new KeyFactory(new EngineKeyFactorySpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns a `KeyFactory` object that converts public/private keys of the specified algorithm. A new `KeyFactory`
    /// object encapsulating the `KeyFactorySpi` implementation from the specified provider is returned. Note that the
    /// specified provider does not have to be registered in the provider list.
    static KeyFactory getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.KeyFactory#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.keyfactories : EngineKeyFactorySpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyFactory, algorithm, provider);
        return new KeyFactory(new EngineKeyFactorySpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns the provider of this key factory object.
    final Provider getProvider()
    {
        // port:body java.security.KeyFactory#getProvider()
        serviceIterator = null; // getProvider disables failover
        return provider;
        // port:end-body
    }

    /// Gets the name of the algorithm associated with this `KeyFactory`.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Update the active `KeyFactorySpi` of this class and return the next implementation for failover. If no more
    /// implementations are available, this method returns null. However, the active spi of this class is never set to
    /// `null`.
    private KeyFactorySpi nextSpi(KeyFactorySpi oldSpi)
    {
        // port:body java.security.KeyFactory#nextSpi(KeyFactorySpi)
        if (oldSpi !is null && oldSpi !is spi)
            return spi;
        serviceIterator = null;
        return null;
        // port:end-body
    }

    /// Generates a public key object from the provided key specification (key material).
    final PublicKey generatePublic(KeySpec keySpec)
    {
        // port:body java.security.KeyFactory#generatePublic(KeySpec)
        // KeyFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static
        // member reaches them, as Java's java.security package does.
        static abstract class Access : KeyFactorySpi
        {
            static PublicKey call(KeyFactorySpi spi, KeySpec keySpec)
            {
                return spi.engineGeneratePublic(keySpec);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(spi, keySpec);
        // port:end-body
    }

    /// Generates a private key object from the provided key specification (key material).
    final PrivateKey generatePrivate(KeySpec keySpec)
    {
        // port:body java.security.KeyFactory#generatePrivate(KeySpec)
        static abstract class Access : KeyFactorySpi
        {
            static PrivateKey call(KeyFactorySpi spi, KeySpec keySpec)
            {
                return spi.engineGeneratePrivate(keySpec);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(spi, keySpec);
        // port:end-body
    }

    /// Translates a key object, whose provider may be unknown or potentially untrusted, into a corresponding key object
    /// of this key factory.
    final Key translateKey(Key key)
    {
        // port:body java.security.KeyFactory#translateKey(Key)
        static abstract class Access : KeyFactorySpi
        {
            static Key call(KeyFactorySpi spi, Key key)
            {
                return spi.engineTranslateKey(key);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(spi, key);
        // port:end-body
    }

    // port:pending java.security.KeyFactory#debug: a constant whose initializer is not a literal

    // port:pending java.security.KeyFactory#getKeySpec(Key,Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)
}

@("port:oracle java.security.KeyFactory#<init>(KeyFactorySpi,Provider,String)")
unittest
{
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "");
        assert(made.getAlgorithm() == "");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a");
        assert(made.getAlgorithm() == "a");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "abc");
        assert(made.getAlgorithm() == "abc");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "ABC");
        assert(made.getAlgorithm() == "ABC");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a-b");
        assert(made.getAlgorithm() == "a-b");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rwx");
        assert(made.getAlgorithm() == "rwx");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rw-r--r--");
        assert(made.getAlgorithm() == "rw-r--r--");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0");
        assert(made.getAlgorithm() == "0");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "123");
        assert(made.getAlgorithm() == "123");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1");
        assert(made.getAlgorithm() == "-1");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ");
        assert(made.getAlgorithm() == " ");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\U0001F600");
        assert(made.getAlgorithm() == "\U0001F600");
    }
    {
        auto made = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\uFFFD");
        assert(made.getAlgorithm() == "\uFFFD");
    }
}

@("port:oracle java.security.KeyFactory#<init>(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory(""))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory("KeyFactory"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyFactory(" KeyFactory not available"))));
}

@("port:oracle java.security.KeyFactory#generatePrivate(KeySpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "abc").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "ABC").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a-b").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rwx").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rw-r--r--").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "0").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "123").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "-1").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                " ").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\u00E9t\u00E9").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\U0001F600").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\uFFFD").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "Could not generate private key").generatePrivate(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.KeyFactory#generatePublic(KeySpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "abc").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "ABC").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a-b").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rwx").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rw-r--r--").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "0").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "123").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "-1").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                " ").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\u00E9t\u00E9").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\U0001F600").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\uFFFD").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "Could not generate public key").generatePublic(cast(KeySpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.KeyFactory#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyFactory.getInstance("null algorithm name"))));
}

@("port:oracle java.security.KeyFactory#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("rwx", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("rw-r--r--", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(KeyFactory.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("\U0001F600", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("\uFFFD", cast(Provider) null))));
    {
        auto thrown = collectException(KeyFactory.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("KeyFactory", cast(Provider) null))));
}

@("port:oracle java.security.KeyFactory#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance(" ", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(KeyFactory.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("KeyFactory", "KeyFactory"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("123", "KeyFactory"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rwx", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\U0001F600", "KeyFactory"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("0", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rwx", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("a-b", "rwx"))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("a-b", ""))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("KeyFactory", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rw-r--r--", "123"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("rw-r--r--", "0"))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("0", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance(" ", "null algorithm name"))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("0", ""))));
    assert(threw!IllegalArgumentException(collectException(KeyFactory.getInstance("123", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\U0001F600", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\uFFFD", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\uFFFD", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("KeyFactory", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\U0001F600", "KeyFactory"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\u00E9t\u00E9", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("ABC", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("null algorithm name", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\uFFFD", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance(" ", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\u00E9t\u00E9", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("ABC", "\uFFFD"))));
    {
        auto thrown = collectException(KeyFactory.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("ABC", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("\U0001F600", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("123", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyFactory.getInstance("KeyFactory", " "))));
}

@("port:oracle java.security.KeyFactory#getProvider()")
unittest
{
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "abc").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "ABC").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a-b").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rwx").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rw-r--r--").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "123").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\u00E9t\u00E9").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\U0001F600").getProvider() is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\uFFFD").getProvider() is null);
}

@("port:oracle java.security.KeyFactory#nextSpi(KeyFactorySpi)")
unittest
{
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "").nextSpi(cast(KeyFactorySpi) null) is null);
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "abc");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "ABC");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a-b");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rwx");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rw-r--r--");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "123");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\U0001F600");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
    {
        auto receiver = new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\uFFFD");
        assert(receiver.nextSpi(cast(KeyFactorySpi) null) is null);
    }
}

@("port:oracle java.security.KeyFactory#translateKey(Key)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "abc").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "ABC").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "a-b").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rwx").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "rw-r--r--").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "0").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "123").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "-1").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                " ").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\u00E9t\u00E9").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\U0001F600").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "\uFFFD").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
                "Could not translate key").translateKey(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
