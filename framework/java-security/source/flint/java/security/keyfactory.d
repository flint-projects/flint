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

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyFactory sha256:fee04693f02a0d61e6d538888d7b71e9f98ebfc4909120b7fae7082af805d736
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
// port:end
