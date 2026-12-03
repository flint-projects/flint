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
// KeyGenerator.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.KeyGenerator`.
module flint.javax.crypto.keygenerator;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.keygeneratorspi : KeyGeneratorSpi;
import flint.java.security.provider : Provider;
import flint.java.security.provider : ProviderService;
import flint.javax.crypto.secretkey : SecretKey;
import flint.java.security.securerandom : SecureRandom;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.engine.aot.any : Any;
import flint.java.util.iterator : Iterator;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.KeyGenerator sha256:4ee8d595b4ebcf5558fd2ec2fa714c02ac767048c8f9f10341b03367b373cdf6
/// This class provides the functionality of a secret (symmetric) key generator. Key generators are constructed using
/// one of the `getInstance` class methods of this class. `KeyGenerator` objects are reusable, i.e., after a key has
/// been generated, the same `KeyGenerator` object can be re-used to generate further keys. There are two ways to
/// generate a key: in an algorithm-independent manner, and in an algorithm-specific manner. The only difference between
/// the two is the initialization of the object: Algorithm-Independent Initialization All key generators share the
/// concepts of a keysize and a source of randomness. There is an `java.security.SecureRandom) init` method in this
/// `KeyGenerator` class that takes these two universally shared types of arguments. There is also one that takes just a
/// `keysize` argument, and uses the `SecureRandom` implementation of the highest-priority installed provider as the
/// source of randomness (or a system-provided source of randomness if none of the installed providers supply a
/// SecureRandom implementation), and one that takes just a source of randomness. Since no other parameters are
/// specified when you call the above algorithm-independent `init` methods, it is up to the provider what to do about
/// the algorithm-specific parameters (if any) to be associated with each of the keys. Algorithm-Specific Initialization
/// For situations where a set of algorithm-specific parameters already exists, there are two `init` methods that have
/// an `AlgorithmParameterSpec` argument. One also has a `SecureRandom` argument, while the other uses the SecureRandom
/// implementation of the highest-priority installed provider as the source of randomness (or a system-provided source
/// of randomness if none of the installed providers supply a SecureRandom implementation). In case the client does not
/// explicitly initialize the `KeyGenerator` (via a call to an `init` method), each provider must supply (and document)
/// a default initialization. See the Keysize Restriction sections of the {@extLink security_guide_jdk_providers JDK
/// Providers} document for information on the `KeyGenerator` defaults used by JDK providers. However, note that
/// defaults may vary across different providers. Additionally, the default value for a provider may change in a future
/// version. Therefore, it is recommended to explicitly initialize the `KeyGenerator` instead of relying on
/// provider-specific defaults. Every implementation of the Java platform is required to support the following standard
/// `KeyGenerator` algorithms with the keysizes in parentheses: `AES` (128) `DESede` (168) `HmacSHA1` `HmacSHA256` These
/// algorithms are described in the <a href= "{@docRoot}/../specs/security/standard-names.html#keygenerator-algorithms">
/// KeyGenerator section</a> of the Java Security Standard Algorithm Names Specification. Consult the release
/// documentation for your implementation to see if any other algorithms are supported.
class KeyGenerator
{
    private enum int I_NONE = 1;
    private enum int I_RANDOM = 2;
    private enum int I_PARAMS = 3;
    private enum int I_SIZE = 4;
    private Provider provider;
    private KeyGeneratorSpi spi;
    private string algorithm;
    private Any lock;
    private Iterator!ProviderService serviceIterator;
    private int initType;
    private int initKeySize;
    private AlgorithmParameterSpec initParams;
    private SecureRandom initRandom;

    /// Creates a `KeyGenerator` object.
    protected this(KeyGeneratorSpi keyGenSpi, Provider provider, string algorithm)
    {
        // port:body javax.crypto.KeyGenerator#<init>(KeyGeneratorSpi,Provider,String)
        this.spi = keyGenSpi;
        this.provider = provider;
        this.algorithm = algorithm;
        // port:end-body
    }

    private this(string algorithm)
    {
        // port:body javax.crypto.KeyGenerator#<init>(String)
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.keygenerators : EngineKeyGeneratorSpi;

        // The build-time table has one service per name, so there is no provider failover (serviceIterator stays null).
        this.algorithm = algorithm;
        auto service = getService(ServiceType.keyGenerator, algorithm);
        this.spi = new EngineKeyGeneratorSpi(service.entry);
        this.provider = service.provider;
        this.initType = I_NONE;
        // port:end-body
    }

    private string getProviderName()
    {
        // port:body javax.crypto.KeyGenerator#getProviderName()
        return provider is null ? "(no provider)" : provider.getName();
        // port:end-body
    }

    /// Returns the algorithm name of this `KeyGenerator` object. This is the same name that was specified in one of the
    /// `getInstance` calls that created this `KeyGenerator` object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a `KeyGenerator` object that generates secret keys for the specified algorithm. This method traverses
    /// the list of registered security providers, starting with the most preferred provider. A new `KeyGenerator`
    /// object encapsulating the `KeyGeneratorSpi` implementation from the first provider that supports the specified
    /// algorithm is returned. Note that the list of registered providers may be retrieved via the
    /// `Security.getProviders()` method.
    static KeyGenerator getInstance(string algorithm)
    {
        // port:body javax.crypto.KeyGenerator#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return new KeyGenerator(algorithm);
        // port:end-body
    }

    /// Returns a `KeyGenerator` object that generates secret keys for the specified algorithm. A new `KeyGenerator`
    /// object encapsulating the `KeyGeneratorSpi` implementation from the specified provider is returned. The specified
    /// provider must be registered in the security provider list. Note that the list of registered providers may be
    /// retrieved via the `Security.getProviders()` method.
    static KeyGenerator getInstance(string algorithm, string provider)
    {
        // port:body javax.crypto.KeyGenerator#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.keygenerators : EngineKeyGeneratorSpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyGenerator, algorithm, provider);
        return new KeyGenerator(new EngineKeyGeneratorSpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns a `KeyGenerator` object that generates secret keys for the specified algorithm. A new `KeyGenerator`
    /// object encapsulating the `KeyGeneratorSpi` implementation from the specified provider object is returned. Note
    /// that the specified provider object does not have to be registered in the provider list.
    static KeyGenerator getInstance(string algorithm, Provider provider)
    {
        // port:body javax.crypto.KeyGenerator#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.javax.crypto.internal.keygenerators : EngineKeyGeneratorSpi;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyGenerator, algorithm, provider);
        return new KeyGenerator(new EngineKeyGeneratorSpi(service.entry), service.provider, algorithm);
        // port:end-body
    }

    /// Returns the provider of this `KeyGenerator` object.
    final Provider getProvider()
    {
        // port:body javax.crypto.KeyGenerator#getProvider()
        disableFailover();
        return provider;
        // port:end-body
    }

    /// Update the active spi of this class and return the next implementation for failover. If no more implementations
    /// are available, this method returns `null`. However, the active spi of this class is never set to `null`.
    private KeyGeneratorSpi nextSpi(KeyGeneratorSpi oldSpi, bool reinit)
    {
        // port:body javax.crypto.KeyGenerator#nextSpi(KeyGeneratorSpi,boolean)
        if (oldSpi !is null && oldSpi !is spi)
            return spi;
        // Without a service iterator there is no other provider to fail over to.
        disableFailover();
        return null;
        // port:end-body
    }

    package void disableFailover()
    {
        // port:body javax.crypto.KeyGenerator#disableFailover()
        serviceIterator = null;
        initType = 0;
        initParams = null;
        initRandom = null;
        // port:end-body
    }

    /// Initializes this key generator.
    final void init(SecureRandom random)
    {
        // port:body javax.crypto.KeyGenerator#init(SecureRandom)
        // KeyGeneratorSpi's engine methods are protected; D's protected has no package access, so a subclass's static
        // member reaches them, as Java's javax.crypto package does.
        static abstract class Access : KeyGeneratorSpi
        {
            static void call(KeyGeneratorSpi spi, SecureRandom random)
            {
                spi.engineInit(random);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(spi, random);
        // port:end-body
    }

    /// Initializes this key generator with the specified parameter set. If this key generator requires any random
    /// bytes, it will get them using the `java.security.SecureRandom` implementation of the highest-priority installed
    /// provider as the source of randomness. (If none of the installed providers supply an implementation of
    /// SecureRandom, a system-provided source of randomness will be used.)
    final void init(AlgorithmParameterSpec params)
    {
        // port:body javax.crypto.KeyGenerator#init(AlgorithmParameterSpec)
        init(params, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes this key generator with the specified parameter set and a user-provided source of randomness.
    final void init(AlgorithmParameterSpec params, SecureRandom random)
    {
        // port:body javax.crypto.KeyGenerator#init(AlgorithmParameterSpec,SecureRandom)
        static abstract class Access : KeyGeneratorSpi
        {
            static void call(KeyGeneratorSpi spi, AlgorithmParameterSpec params, SecureRandom random)
            {
                spi.engineInit(params, random);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(spi, params, random);
        // port:end-body
    }

    /// Initializes this key generator for a certain keysize. If this key generator requires any random bytes, it will
    /// get them using the `java.security.SecureRandom` implementation of the highest-priority installed provider as the
    /// source of randomness. (If none of the installed providers supply an implementation of SecureRandom, a
    /// system-provided source of randomness will be used.)
    final void init(int keysize)
    {
        // port:body javax.crypto.KeyGenerator#init(int)
        init(keysize, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes this key generator for a certain keysize, using a user-provided source of randomness.
    final void init(int keysize, SecureRandom random)
    {
        // port:body javax.crypto.KeyGenerator#init(int,SecureRandom)
        static abstract class Access : KeyGeneratorSpi
        {
            static void call(KeyGeneratorSpi spi, int keysize, SecureRandom random)
            {
                spi.engineInit(keysize, random);
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        Access.call(spi, keysize, random);
        // port:end-body
    }

    /// Generates a secret key.
    final SecretKey generateKey()
    {
        // port:body javax.crypto.KeyGenerator#generateKey()
        static abstract class Access : KeyGeneratorSpi
        {
            static SecretKey call(KeyGeneratorSpi spi)
            {
                return spi.engineGenerateKey();
            }
        }

        if (spi is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        return Access.call(spi);
        // port:end-body
    }

    // port:pending javax.crypto.KeyGenerator#pdebug: a constant whose initializer is not a literal

    // port:pending javax.crypto.KeyGenerator#skipDebug: a constant whose initializer is not a literal
}
// port:end
