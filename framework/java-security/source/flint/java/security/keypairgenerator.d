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
// KeyPairGenerator.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyPairGenerator`.
module flint.java.security.keypairgenerator;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.keypair : KeyPair;
import flint.java.security.keypairgeneratorspi : KeyPairGeneratorSpi;
import flint.java.security.provider : Provider;
import flint.java.security.securerandom : SecureRandom;
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyPairGenerator sha256:c80f2d0006fc66c4e7117ce72997f6040fcdd0bd73d674266782111a0f624941
/// The `KeyPairGenerator` class is used to generate pairs of public and private keys. Key pair generators are
/// constructed using the `getInstance` factory methods (static methods that return instances of a given class). A Key
/// pair generator for a particular algorithm creates a public/private key pair that can be used with this algorithm. It
/// also associates algorithm-specific parameters with each of the generated keys. There are two ways to generate a key
/// pair: in an algorithm-independent manner, and in an algorithm-specific manner. The only difference between the two
/// is the initialization of the object: Algorithm-Independent Initialization All key pair generators share the concepts
/// of a keysize and a source of randomness. The keysize is interpreted differently for different algorithms (e.g., in
/// the case of the DSA algorithm, the keysize corresponds to the length of the modulus). There is an
/// `java.security.SecureRandom) initialize` method in this `KeyPairGenerator` class that takes these two universally
/// shared types of arguments. There is also one that takes just a `keysize` argument, and uses the `SecureRandom`
/// implementation of the highest-priority installed provider as the source of randomness. (If none of the installed
/// providers supply an implementation of `SecureRandom`, a system-provided source of randomness is used.) Since no
/// other parameters are specified when you call the above algorithm-independent `initialize` methods, it is up to the
/// provider what to do about the algorithm-specific parameters (if any) to be associated with each of the keys. If the
/// algorithm is the DSA algorithm, and the keysize (modulus size) is 512, 768, 1024, or 2048, then the Sun provider
/// uses a set of precomputed values for the `p`, `q`, and `g` parameters. If the modulus size is not one of the above
/// values, the Sun provider creates a new set of parameters. Other providers might have precomputed parameter sets for
/// more than just the modulus sizes mentioned above. Still others might not have a list of precomputed parameters at
/// all and instead always create new parameter sets. Algorithm-Specific Initialization For situations where a set of
/// algorithm-specific parameters already exists (e.g., so-called community parameters in DSA), there are two
/// `initialize` methods that have an `AlgorithmParameterSpec` argument. One also has a `SecureRandom` argument, while
/// the other uses the `SecureRandom` implementation of the highest-priority installed provider as the source of
/// randomness. (If none of the installed providers supply an implementation of `SecureRandom`, a system-provided source
/// of randomness is used.) In case the client does not explicitly initialize the `KeyPairGenerator` (via a call to an
/// `initialize` method), each provider must supply (and document) a default initialization. See the Keysize Restriction
/// sections of the {@extLink security_guide_jdk_providers JDK Providers} document for information on the
/// `KeyPairGenerator` defaults used by JDK providers. However, note that defaults may vary across different providers.
/// Additionally, the default value for a provider may change in a future version. Therefore, it is recommended to
/// explicitly initialize the `KeyPairGenerator` instead of relying on provider-specific defaults. Note that this class
/// is abstract and extends from `KeyPairGeneratorSpi` for historical reasons. Application developers should only take
/// notice of the methods defined in this `KeyPairGenerator` class; all the methods in the superclass are intended for
/// cryptographic service providers who wish to supply their own implementations of key pair generators. Every
/// implementation of the Java platform is required to support the following standard `KeyPairGenerator` algorithms and
/// keysizes in parentheses: `DiffieHellman` (1024, 2048, 4096) `DSA` (1024, 2048) `RSA` (1024, 2048, 4096) These
/// algorithms are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#keypairgenerator-algorithms"> KeyPairGenerator section</a> of the
/// Java Security Standard Algorithm Names Specification. Consult the release documentation for your implementation to
/// see if any other algorithms are supported.
abstract class KeyPairGenerator : KeyPairGeneratorSpi
{
    private string algorithm;
    package Provider provider;

    /// Creates a `KeyPairGenerator` object for the specified algorithm.
    protected this(string algorithm)
    {
        this.algorithm = algorithm;
    }

    /// Returns the standard name of the algorithm for this key pair generator. See the KeyPairGenerator section in the
    /// <a href= "{@docRoot}/../specs/security/standard-names.html#keypairgenerator-algorithms"> Java Security Standard
    /// Algorithm Names Specification</a> for information about standard algorithm names.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a `KeyPairGenerator` object that generates public/private key pairs for the specified algorithm. This
    /// method traverses the list of registered security Providers, starting with the most preferred Provider. A new
    /// `KeyPairGenerator` object encapsulating the `KeyPairGeneratorSpi` implementation from the first provider that
    /// supports the specified algorithm is returned. Note that the list of registered providers may be retrieved via
    /// the `Security.getProviders()` method.
    static KeyPairGenerator getInstance(string algorithm)
    {
        // port:body java.security.KeyPairGenerator#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The first provider with the algorithm, or "<algorithm> KeyPairGenerator not available".
        return getInstance(algorithm, getService(ServiceType.keyPairGenerator, algorithm).provider);
        // port:end-body
    }

    /// Returns a `KeyPairGenerator` object that generates public/private key pairs for the specified algorithm. A new
    /// `KeyPairGenerator` object encapsulating the `KeyPairGeneratorSpi` implementation from the specified provider is
    /// returned. The specified provider must be registered in the security provider list. Note that the list of
    /// registered providers may be retrieved via the `Security.getProviders()` method.
    static KeyPairGenerator getInstance(string algorithm, string provider)
    {
        // port:body java.security.KeyPairGenerator#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return getInstance(algorithm, getService(ServiceType.keyPairGenerator, algorithm, provider).provider);
        // port:end-body
    }

    /// Returns a `KeyPairGenerator` object that generates public/private key pairs for the specified algorithm. A new
    /// `KeyPairGenerator` object encapsulating the `KeyPairGeneratorSpi` implementation from the specified provider is
    /// returned. Note that the specified provider does not have to be registered in the provider list.
    static KeyPairGenerator getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.KeyPairGenerator#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.keypairgenerators : EngineKeyPairGeneratorSpi;

        // KeyPairGenerator.Delegate: the engine's SPI behind the abstract KeyPairGenerator.
        static final class Delegate : KeyPairGenerator
        {
            private KeyPairGeneratorSpi spi;

            this(KeyPairGeneratorSpi spi, string algorithm)
            {
                super(algorithm);
                this.spi = spi;
            }

            override void initialize(int keysize, SecureRandom random)
            {
                spi.initialize(keysize, random);
            }

            override void initialize(AlgorithmParameterSpec params, SecureRandom random)
            {
                spi.initialize(params, random);
            }

            override KeyPair generateKeyPair()
            {
                return spi.generateKeyPair();
            }
        }

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.keyPairGenerator, algorithm, provider);
        auto generator = new Delegate(new EngineKeyPairGeneratorSpi(service.entry), algorithm);
        generator.provider = service.provider;
        return generator;
        // port:end-body
    }

    /// Returns the provider of this key pair generator object.
    final Provider getProvider()
    {
        // port:body java.security.KeyPairGenerator#getProvider()
        disableFailover();
        return this.provider;
        // port:end-body
    }

    package void disableFailover() pure nothrow @nogc
    {
        // port:translated java.security.KeyPairGenerator#disableFailover():
    }

    /// Initializes the key pair generator for a certain keysize using a default parameter set and the `SecureRandom`
    /// implementation of the highest-priority installed provider as the source of randomness. (If none of the installed
    /// providers supply an implementation of `SecureRandom`, a system-provided source of randomness is used.)
    void initialize(int keysize)
    {
        // port:body java.security.KeyPairGenerator#initialize(int)
        initialize(keysize, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes the key pair generator for a certain keysize with the given source of randomness (and a default
    /// parameter set).
    override void initialize(int keysize, SecureRandom random)
    {
        // port:translated java.security.KeyPairGenerator#initialize(int,SecureRandom):
    }

    /// Initializes the key pair generator using the specified parameter set and the `SecureRandom` implementation of
    /// the highest-priority installed provider as the source of randomness. (If none of the installed providers supply
    /// an implementation of `SecureRandom`, a system-provided source of randomness is used.) This concrete method has
    /// been added to this previously-defined abstract class. This method calls the KeyPairGeneratorSpi
    /// `java.security.spec.AlgorithmParameterSpec, java.security.SecureRandom) initialize` method, passing it `params`
    /// and a source of randomness (obtained from the highest-priority installed provider or system-provided if none of
    /// the installed providers supply one). That `initialize` method always throws an `UnsupportedOperationException`
    /// if it is not overridden by the provider.
    void initialize(AlgorithmParameterSpec params)
    {
        // port:body java.security.KeyPairGenerator#initialize(AlgorithmParameterSpec)
        initialize(params, cast(SecureRandom) null);
        // port:end-body
    }

    /// Initializes the key pair generator with the given parameter set and source of randomness. This concrete method
    /// has been added to this previously-defined abstract class. This method calls the KeyPairGeneratorSpi
    /// `java.security.spec.AlgorithmParameterSpec, java.security.SecureRandom) initialize` method, passing it `params`
    /// and `random`. That `initialize` method always throws an `UnsupportedOperationException` if it is not overridden
    /// by the provider.
    override void initialize(AlgorithmParameterSpec params, SecureRandom random)
    {
        // port:translated java.security.KeyPairGenerator#initialize(AlgorithmParameterSpec,SecureRandom):
    }

    /// Generates a key pair. If this `KeyPairGenerator` has not been initialized explicitly, provider-specific defaults
    /// will be used for the size and other (algorithm-specific) values of the generated keys. This will generate a new
    /// key pair every time it is called. This method is functionally equivalent to `generateKeyPair`.
    final KeyPair genKeyPair()
    {
        // port:translated java.security.KeyPairGenerator#genKeyPair(): B1 B12
        return generateKeyPair();
    }

    /// Generates a key pair. If this `KeyPairGenerator` has not been initialized explicitly, provider-specific defaults
    /// will be used for the size and other (algorithm-specific) values of the generated keys. This will generate a new
    /// key pair every time it is called. This method is functionally equivalent to `genKeyPair`.
    override KeyPair generateKeyPair()
    {
        // port:translated java.security.KeyPairGenerator#generateKeyPair(): B1 B2
        return null;
    }

    // port:pending java.security.KeyPairGenerator#getInstance(Instance,String): type Instance does not resolve to a pinned type

    // port:pending java.security.KeyPairGenerator#pdebug: a constant whose initializer is not a literal

    // port:pending java.security.KeyPairGenerator#skipDebug: a constant whose initializer is not a literal

    // port:pending java.security.KeyPairGenerator.Delegate: a nested class (R13)
}

@("port:oracle java.security.KeyPairGenerator#disableFailover()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, KeyPairGenerator)];
    storage[] = __traits(initSymbol, KeyPairGenerator)[];
    auto self = cast(KeyPairGenerator) storage.ptr; // no constructor: the body never reads it
    self.KeyPairGenerator.disableFailover();
}

@("port:oracle java.security.KeyPairGenerator#generateKeyPair()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, KeyPairGenerator)];
    storage[] = __traits(initSymbol, KeyPairGenerator)[];
    auto self = cast(KeyPairGenerator) storage.ptr; // no constructor: the body never reads it
    assert(self.KeyPairGenerator.generateKeyPair() is null);
}

@("port:oracle java.security.KeyPairGenerator#getInstance(String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyPairGenerator.getInstance(""))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("ABC"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rwx"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("0"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance(" "))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\uFFFD"))) is typeid(NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("null algorithm name"))) is typeid(
            NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("KeyPairGenerator"))) is typeid(
            NoSuchAlgorithmException));
    assert(typeid(collectException(KeyPairGenerator.getInstance(" KeyPairGenerator not available"))) is typeid(
            NoSuchAlgorithmException));
}

@("port:oracle java.security.KeyPairGenerator#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyPairGenerator.getInstance("",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("ABC",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rwx",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("0",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance(" ",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\uFFFD",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("null algorithm name",
            cast(Provider) null))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("KeyPairGenerator",
            cast(Provider) null))) is typeid(IllegalArgumentException));
}

@("port:oracle java.security.KeyPairGenerator#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(KeyPairGenerator.getInstance("", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("ABC", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rwx", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--",
            "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("0", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1", "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance(" ", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9",
            "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600",
            "\U0001F600"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\uFFFD", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("null algorithm name",
            "null algorithm name"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("KeyPairGenerator",
            "KeyPairGenerator"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance(" ", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123", ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc", "0"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--",
            "rw-r--r--"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600",
            "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9",
            "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc", "\U0001F600"))) is typeid(
            NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9",
            "-1"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a", "abc"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("ABC", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("null algorithm name",
            "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b", "123"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--", "a"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("a-b", "\U0001F600"))) is typeid(
            NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("KeyPairGenerator",
            ""))) is typeid(IllegalArgumentException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("rw-r--r--",
            "\u00E9t\u00E9"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("123", "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("abc", "\uFFFD"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\u00E9t\u00E9",
            "rwx"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1", "a-b"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("-1", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("ABC", "ABC"))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("0", " "))) is typeid(NoSuchProviderException));
    assert(typeid(collectException(KeyPairGenerator.getInstance("\U0001F600", "-1"))) is typeid(NoSuchProviderException));
}

@("port:oracle java.security.KeyPairGenerator#initialize(AlgorithmParameterSpec,SecureRandom)")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, KeyPairGenerator)];
    storage[] = __traits(initSymbol, KeyPairGenerator)[];
    auto self = cast(KeyPairGenerator) storage.ptr; // no constructor: the body never reads it
    self.KeyPairGenerator.initialize(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null);
}

@("port:oracle java.security.KeyPairGenerator#initialize(int,SecureRandom)")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, KeyPairGenerator)];
    storage[] = __traits(initSymbol, KeyPairGenerator)[];
    auto self = cast(KeyPairGenerator) storage.ptr; // no constructor: the body never reads it
    self.KeyPairGenerator.initialize(0, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(1, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize((-1), cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(2, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(3, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(7, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(10, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(31, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(32, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(63, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(64, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(100, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize((-100), cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(255, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(256, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(1000, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(65_535, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(65_536, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(2_147_483_647, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(int.min, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(2_147_483_646, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize((-2_147_483_647), cast(SecureRandom) null);
    self.KeyPairGenerator.initialize(305_419_896, cast(SecureRandom) null);
    self.KeyPairGenerator.initialize((-305_419_896), cast(SecureRandom) null);
}
// port:end
