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
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyFactory sha256:426b384e7a285252c4c3d5d864e480b1bcacd161bf265671bde4fda60459a4a1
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

    assert(typeid(collectException(new KeyFactory(""))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("a"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("abc"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("ABC"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("a-b"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("rwx"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("rw-r--r--"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("0"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("123"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("-1"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory(" "))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("\u00E9t\u00E9"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("\U0001F600"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("\uFFFD"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory("KeyFactory"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(new KeyFactory(" KeyFactory not available"))) is typeid(NoSuchAlgorithmException));
}

@("port:oracle java.security.KeyFactory#generatePrivate(KeySpec)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "")
            .generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a")
            .generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "abc").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "ABC").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "a-b").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rwx").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rw-r--r--").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0")
            .generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "123").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1")
            .generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ")
            .generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\u00E9t\u00E9").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\U0001F600").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\uFFFD").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "Could not generate private key").generatePrivate(cast(KeySpec) null))) is typeid(NullPointerException));
}

@("port:oracle java.security.KeyFactory#generatePublic(KeySpec)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "")
            .generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a")
            .generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "abc").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "ABC").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "a-b").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rwx").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rw-r--r--").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0")
            .generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "123").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1")
            .generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ")
            .generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\u00E9t\u00E9").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\U0001F600").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\uFFFD").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "Could not generate public key").generatePublic(cast(KeySpec) null))) is typeid(NullPointerException));
}

@("port:oracle java.security.KeyFactory#getInstance(String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyFactory.getInstance(""))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("a"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("abc"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("a-b"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("rwx"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("rw-r--r--"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("0"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("123"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("-1"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance(" "))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("\u00E9t\u00E9"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyFactory.getInstance("null algorithm name"))) is typeid(NoSuchAlgorithmException));
}

@("port:oracle java.security.KeyFactory#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyFactory.getInstance("", cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("a", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("abc",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("a-b",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("rwx",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("rw-r--r--",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("0", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("123",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("-1", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance(" ", cast(Provider) null))) is typeid(
            IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("\u00E9t\u00E9",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("null algorithm name",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("KeyFactory",
            cast(Provider) null))) is typeid(IllegalArgumentException));
}

@("port:oracle java.security.KeyFactory#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyFactory.getInstance("", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("a", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("abc", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("a-b", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("rwx", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("rw-r--r--", "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("0", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("123", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("-1", "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance(" ", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\u00E9t\u00E9",
            "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600",
            "\U0001F600"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("null algorithm name",
            "null algorithm name"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("KeyFactory",
            "KeyFactory"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("123", "KeyFactory"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("rwx", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600",
            "KeyFactory"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("0", "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("rwx", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("a-b", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("a-b", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("KeyFactory", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("rw-r--r--", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("rw-r--r--", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("0", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance(" ",
            "null algorithm name"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("0", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("123", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600", "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("KeyFactory", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600",
            "KeyFactory"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\u00E9t\u00E9",
            "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("null algorithm name",
            "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\uFFFD", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance(" ", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\u00E9t\u00E9",
            "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("null algorithm name",
            "null algorithm name"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("ABC", "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("\U0001F600", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("123", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyFactory.getInstance("KeyFactory", " "))) is typeid(NoSuchProviderException));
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
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "abc").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "ABC").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a-b").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rwx").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "rw-r--r--")
            .nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "123").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ").nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\u00E9t\u00E9")
            .nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\U0001F600")
            .nextSpi(cast(KeyFactorySpi) null) is null);
    assert(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "\uFFFD").nextSpi(
            cast(KeyFactorySpi) null) is null);
}

@("port:oracle java.security.KeyFactory#translateKey(Key)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "")
            .translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "a")
            .translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "abc").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "ABC").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "a-b").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rwx").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "rw-r--r--").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "0")
            .translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "123").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, "-1")
            .translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null, " ")
            .translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\u00E9t\u00E9").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\U0001F600").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "\uFFFD").translateKey(cast(Key) null))) is typeid(NullPointerException));
    assert(typeid(collectException(new KeyFactory(cast(KeyFactorySpi) null, cast(Provider) null,
            "Could not translate key").translateKey(cast(Key) null))) is typeid(NullPointerException));
}
// port:end
