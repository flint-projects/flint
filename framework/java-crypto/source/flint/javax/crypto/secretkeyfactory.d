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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// SecretKeyFactory.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.SecretKeyFactory`.
module flint.javax.crypto.secretkeyfactory;

import flint.java.security.spec.keyspec : KeySpec;
import flint.java.security.provider : Provider;
import flint.java.security.provider : ProviderService;
import flint.javax.crypto.secretkey : SecretKey;
import flint.javax.crypto.secretkeyfactoryspi : SecretKeyFactorySpi;
import flint.engine.aot.any : Any;
import flint.java.util.iterator : Iterator;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.SecretKeyFactory sha256:6de048b1bc104d7baddbd22114cfed5899ff651095b3eec6f1062d884d54b0e8
/// This class represents a factory for secret keys. <P> Key factories are used to convert <I>keys</I> (opaque
/// cryptographic keys of type `Key`) into <I>key specifications</I> (transparent representations of the underlying key
/// material), and vice versa. Secret key factories operate only on secret (symmetric) keys. <P> Key factories are
/// bidirectional, i.e., they allow to build an opaque key object from a given key specification (key material), or to
/// retrieve the underlying key material of a key object in a suitable format. <P> Application developers should refer
/// to their provider's documentation to find out which key specifications are supported by the `generateSecret` and
/// `java.lang.Class) getKeySpec` methods. For example, the DESede (Triple DES) secret-key factory supplied by the
/// "SunJCE" provider supports `DESedeKeySpec` as a transparent representation of Triple DES keys. Every implementation
/// of the Java platform is required to support the following standard `SecretKeyFactory` algorithms: `DESede` These
/// algorithms are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#secretkeyfactory-algorithms"> SecretKeyFactory section</a> of the
/// Java Security Standard Algorithm Names Specification. Consult the release documentation for your implementation to
/// see if any other algorithms are supported.
class SecretKeyFactory
{
    private Provider provider;
    private string algorithm;
    private SecretKeyFactorySpi spi;
    private Any lock;
    private Iterator!ProviderService serviceIterator;

    /// Creates a `SecretKeyFactory` object.
    protected this(SecretKeyFactorySpi keyFacSpi, Provider provider, string algorithm)
    {
        // port:body javax.crypto.SecretKeyFactory#<init>(SecretKeyFactorySpi,Provider,String)
        this.spi = keyFacSpi;
        this.provider = provider;
        this.algorithm = algorithm;
        // port:end-body
    }

    private this(string algorithm)
    {
        // port:body javax.crypto.SecretKeyFactory#<init>(String)
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.secretkeyfactories : EngineSecretKeyFactorySpi;

        // One service per name in the build-time table: no provider failover (serviceIterator stays null).
        this.algorithm = algorithm;
        auto service = getService(ServiceType.secretKeyFactory, algorithm);
        this.spi = new EngineSecretKeyFactorySpi(service.entry);
        this.provider = service.provider;
        // port:end-body
    }

    /// Returns a `SecretKeyFactory` object that converts secret keys of the specified algorithm. This method traverses
    /// the list of registered security providers, starting with the most preferred provider. A new `SecretKeyFactory`
    /// object encapsulating the `SecretKeyFactorySpi` implementation from the first provider that supports the
    /// specified algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static SecretKeyFactory getInstance(string algorithm)
    {
        // port:body javax.crypto.SecretKeyFactory#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return new SecretKeyFactory(algorithm);
        // port:end-body
    }

    /// Returns a `SecretKeyFactory` object that converts secret keys of the specified algorithm. A new
    /// `SecretKeyFactory` object encapsulating the `SecretKeyFactorySpi` implementation from the specified provider is
    /// returned. The specified provider must be registered in the security provider list. Note that the list of
    /// registered providers may be retrieved via the `Security.getProviders()` method.
    static SecretKeyFactory getInstance(string algorithm, string provider)
    {
        // port:body javax.crypto.SecretKeyFactory#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.secretkeyfactories : EngineSecretKeyFactorySpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.secretKeyFactory, algorithm, provider);
        return new SecretKeyFactory(new EngineSecretKeyFactorySpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns a `SecretKeyFactory` object that converts secret keys of the specified algorithm. A new
    /// `SecretKeyFactory` object encapsulating the `SecretKeyFactorySpi` implementation from the specified provider
    /// object is returned. Note that the specified provider object does not have to be registered in the provider list.
    static SecretKeyFactory getInstance(string algorithm, Provider provider)
    {
        // port:body javax.crypto.SecretKeyFactory#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.secretkeyfactories : EngineSecretKeyFactorySpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.secretKeyFactory, algorithm, provider);
        return new SecretKeyFactory(new EngineSecretKeyFactorySpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns the provider of this `SecretKeyFactory` object.
    final Provider getProvider()
    {
        // port:body javax.crypto.SecretKeyFactory#getProvider()
        serviceIterator = null; // getProvider disables failover
        return provider;
        // port:end-body
    }

    /// Returns the algorithm name of this `SecretKeyFactory` object. This is the same name that was specified in one of
    /// the `getInstance` calls that created this `SecretKeyFactory` object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Update the active spi of this class and return the next implementation for failover. If no more implementations
    /// are available, this method returns `null`. However, the active spi of this class is never set to `null`.
    private SecretKeyFactorySpi nextSpi(SecretKeyFactorySpi oldSpi)
    {
        // port:body javax.crypto.SecretKeyFactory#nextSpi(SecretKeyFactorySpi)
        if (oldSpi !is null && oldSpi !is spi)
            return spi;
        serviceIterator = null;
        return null;
        // port:end-body
    }

    /// Generates a `SecretKey` object from the provided key specification (key material).
    final SecretKey generateSecret(KeySpec keySpec)
    {
        // port:body javax.crypto.SecretKeyFactory#generateSecret(KeySpec)
        // SecretKeyFactorySpi's engine methods are protected; D's protected has no package access, so a subclass's static
        // member reaches them, as Java's javax.crypto package does.
        static abstract class Access : SecretKeyFactorySpi
        {
            static SecretKey call(SecretKeyFactorySpi spi, KeySpec keySpec)
            {
                return spi.engineGenerateSecret(keySpec);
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
    /// of this secret-key factory.
    final SecretKey translateKey(SecretKey key)
    {
        // port:body javax.crypto.SecretKeyFactory#translateKey(SecretKey)
        static abstract class Access : SecretKeyFactorySpi
        {
            static SecretKey call(SecretKeyFactorySpi spi, SecretKey key)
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

    // port:pending javax.crypto.SecretKeyFactory#getKeySpec(SecretKey,Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)
}
// port:end
