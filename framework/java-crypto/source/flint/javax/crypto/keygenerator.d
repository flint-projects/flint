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
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.KeyGenerator sha256:273779d2da46c348f7571a802d3fa9cd56b5c1bee53779ffeb69966faf31599a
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

@("port:oracle javax.crypto.KeyGenerator#<init>(KeyGeneratorSpi,Provider,String)")
unittest
{
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "a");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "abc");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "ABC");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "a-b");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "rwx");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "rw-r--r--");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "0");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "123");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "-1");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == " ");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\U0001F600");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\uFFFD");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "KeyGenerator.");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "KeyGenerator.");
    }
    {
        auto made = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " algorithm from: ");
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == " algorithm from: ");
    }
}

@("port:oracle javax.crypto.KeyGenerator#<init>(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator(""))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("KeyGenerator"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator(" KeyGenerator not available"))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator("KeyGenerator."))));
    assert(threw!NoSuchAlgorithmException(collectException(new KeyGenerator(" algorithm from: "))));
}

@("port:oracle javax.crypto.KeyGenerator#disableFailover()")
unittest
{
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600").disableFailover();
    new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD").disableFailover();
}

@("port:oracle javax.crypto.KeyGenerator#generateKey()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "")
                .generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "ABC").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rwx").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "0").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "-1").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").generateKey());
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").generateKey());
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.crypto.KeyGenerator#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(KeyGenerator.getInstance("null algorithm name"))));
}

@("port:oracle javax.crypto.KeyGenerator#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("rwx", cast(Provider) null))));
    {
        auto thrown = collectException(KeyGenerator.getInstance("rw-r--r--", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(KeyGenerator.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyGenerator.getInstance("\U0001F600", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("\uFFFD", cast(Provider) null))));
    {
        auto thrown = collectException(KeyGenerator.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(KeyGenerator.getInstance("KeyGenerator", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle javax.crypto.KeyGenerator#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance(" ", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(KeyGenerator.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("KeyGenerator", "KeyGenerator"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\uFFFD", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("", "0"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rw-r--r--", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("", "KeyGenerator"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("123", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("-1", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("abc", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("abc", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rwx", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rwx", "abc"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rwx", "\uFFFD"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("123", "a"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\U0001F600", "a-b"))));
    assert(threw!IllegalArgumentException(collectException(KeyGenerator.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("abc", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance(" ", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\u00E9t\u00E9", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("-1", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("ABC", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\uFFFD", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "-1"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("0", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("abc", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a-b", "KeyGenerator"))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("\uFFFD", " "))));
    assert(threw!NoSuchProviderException(collectException(KeyGenerator.getInstance("a", "KeyGenerator"))));
}

@("port:oracle javax.crypto.KeyGenerator#getProvider()")
unittest
{
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600").getProvider() is null);
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD").getProvider() is null);
}

@("port:oracle javax.crypto.KeyGenerator#getProviderName()")
unittest
{
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "").getProviderName() == "(no provider)");
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a").getProviderName() == "(no provider)");
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--");
        assert(receiver.getProviderName() == "(no provider)");
    }
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0").getProviderName() == "(no provider)");
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1");
        assert(receiver.getProviderName() == "(no provider)");
    }
    assert(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ").getProviderName() == "(no provider)");
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD");
        assert(receiver.getProviderName() == "(no provider)");
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "(no provider)");
        assert(receiver.getProviderName() == "(no provider)");
    }
}

@("port:oracle javax.crypto.KeyGenerator#init(AlgorithmParameterSpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.crypto.KeyGenerator#init(AlgorithmParameterSpec,SecureRandom)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 2 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                "rw-r--r--").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                "\U0001F600").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                "\uFFFD").init(cast(AlgorithmParameterSpec) null, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "abc").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                    "rw-r--r--").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "123").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "-1").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, " ").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                    "\u00E9t\u00E9").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null,
                    "\U0001F600").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(cast(AlgorithmParameterSpec) null, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
    }
}

@("port:oracle javax.crypto.KeyGenerator#init(SecureRandom)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 2 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "ABC").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rwx").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "0").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "-1").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "abc").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rw-r--r--").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "123").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "-1").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, " ").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
    }
}

@("port:oracle javax.crypto.KeyGenerator#init(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "";
        auto a1 = 0;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a";
        auto a1 = 1;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "abc";
        auto a1 = (-1);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "ABC";
        auto a1 = 2;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a-b";
        auto a1 = 3;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rwx";
        auto a1 = 7;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rw-r--r--";
        auto a1 = 10;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "0";
        auto a1 = 31;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "123";
        auto a1 = 32;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "-1";
        auto a1 = 63;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = " ";
        auto a1 = 64;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\u00E9t\u00E9";
        auto a1 = 100;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\U0001F600";
        auto a1 = (-100);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\uFFFD";
        auto a1 = 255;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "";
        auto a1 = 256;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a";
        auto a1 = 1000;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "abc";
        auto a1 = 65_535;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "ABC";
        auto a1 = 65_536;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a-b";
        auto a1 = 2_147_483_647;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rwx";
        auto a1 = int.min;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rw-r--r--";
        auto a1 = 2_147_483_646;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "0";
        auto a1 = (-2_147_483_647);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "123";
        auto a1 = 305_419_896;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "-1";
        auto a1 = (-305_419_896);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "123";
        auto a1 = (-305_419_896);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "";
        auto a1 = 255;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\U0001F600";
        auto a1 = 100;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "-1";
        auto a1 = 2_147_483_646;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\u00E9t\u00E9";
        auto a1 = 2;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rw-r--r--";
        auto a1 = 2_147_483_647;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a-b";
        auto a1 = 32;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rwx";
        auto a1 = (-1);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "rwx";
        auto a1 = 1000;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "123";
        auto a1 = (-2_147_483_647);
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "";
        auto a1 = 2;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\U0001F600";
        auto a1 = 7;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\u00E9t\u00E9";
        auto a1 = 2_147_483_647;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\uFFFD";
        auto a1 = 2_147_483_647;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\U0001F600";
        auto a1 = 2_147_483_646;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "123";
        auto a1 = 0;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a";
        auto a1 = 31;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "0";
        auto a1 = 2_147_483_646;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = " ";
        auto a1 = 1000;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = " ";
        auto a1 = int.min;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "";
        auto a1 = 65_536;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "\u00E9t\u00E9";
        auto a1 = 255;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a-b";
        auto a1 = 0;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto c1 = cast(KeyGeneratorSpi) null;
        auto c2 = cast(Provider) null;
        auto c3 = "a";
        auto a1 = 0;
        auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.crypto.KeyGenerator#init(int,SecureRandom)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "").init(0, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init((-1), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(3, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(10, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(32, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init(64, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init((-100), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "").init(256, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init(65_535, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(2_147_483_647, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init(2_147_483_646, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(305_419_896, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "abc").init(31, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rwx").init(32, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init((-2_147_483_647), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "ABC").init(0, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, " ").init(1, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "123").init(63, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "-1").init(31, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(305_419_896, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "\U0001F600").init(65_536, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "rw-r--r--").init((-305_419_896), cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                cast(Provider) null, "a-b").init(2_147_483_646, cast(SecureRandom) null));
        assert(threw!NullPointerException(thrown));
    }
    // these cases build a real object that needs native code (oracle.json "natives"): without FlintNativeOpenssl
    // they are skipped, as the hand tests that need it are
    version (FlintNativeOpenssl)
    {
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a").init(1, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(2, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(7, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init(31, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "-1").init(63, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(100, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a").init(1000, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "ABC").init(65_536, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rwx").init(int.min, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init((-2_147_483_647), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "-1").init((-305_419_896), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "123").init((-305_419_896), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(32, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "").init((-100), new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init(32, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\u00E9t\u00E9").init(1000, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(10, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a").init(255, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "0").init(10, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "rw-r--r--").init(256, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "a-b").init(3, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\U0001F600").init(1, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(255, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(65_535, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
        {
            auto thrown = collectException(new KeyGenerator(cast(KeyGeneratorSpi) null,
                    cast(Provider) null, "\uFFFD").init(305_419_896, new SecureRandom()));
            assert(threw!NullPointerException(thrown));
        }
    }
}

@("port:oracle javax.crypto.KeyGenerator#nextSpi(KeyGeneratorSpi,boolean)")
unittest
{
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "abc");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "ABC");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "a-b");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rwx");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "rw-r--r--");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "0");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "123");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "-1");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, " ");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\u00E9t\u00E9");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\U0001F600");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "\uFFFD");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "KeyGenerator initType: ");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, true) is null);
    }
    {
        auto receiver = new KeyGenerator(cast(KeyGeneratorSpi) null, cast(Provider) null, "KeyGenerator initType: ");
        assert(receiver.nextSpi(cast(KeyGeneratorSpi) null, false) is null);
    }
}
// port:end
