/*
 * Copyright (c) 1998, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/javax/crypto/Mac.java.
module flint.javax.crypto.mac;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.security.internal.algorithms : ServiceType;
import flint.java.security.internal.getinstance : getService, Service;
import flint.java.security.key : Key;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.provider : Provider;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.macspi : MacSpi;
import flint.javax.crypto.shortbufferexception : ShortBufferException;

@safe:

/++
A Message Authentication Code (MAC) algorithm: HMAC with the standard names of Temurin's SunJCE (`HmacSHA256`,
`HmacSHA3-512`, `HmacMD5`, ...), computed by the pinned OpenSSL.

Java's `Mac` implements `Cloneable`; `clone()` returns an independent `Mac` with the same key and state. Flint's
services come from a build-time table, so there is no provider failover: the provider is chosen by `getInstance`.
+/
class Mac
{
    private Provider provider;
    private MacSpi spi;
    private string algorithm;
    private bool initialized;

    /// Creates a MAC object from a provider implementation.
    protected this(MacSpi macSpi, Provider provider, string algorithm) pure nothrow @nogc
    {
        this.spi = macSpi;
        this.provider = provider;
        this.algorithm = algorithm;
    }

    /// The algorithm name of this `Mac` object, as `getInstance` received it.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return algorithm;
    }

    /// A `Mac` object that implements the specified MAC algorithm, from the most preferred provider that has it.
    static Mac getInstance(string algorithm)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        Service service;
        try
            service = getService(ServiceType.mac, algorithm);
        catch (NoSuchAlgorithmException)
            throw new NoSuchAlgorithmException("Algorithm " ~ algorithm ~ " not available");
        return new Mac(newMacSpi(service), service.provider, algorithm);
    }

    /// A `Mac` object from the named provider.
    static Mac getInstance(string algorithm, string provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.mac, algorithm, provider);
        return new Mac(newMacSpi(service), service.provider, algorithm);
    }

    /// A `Mac` object from the specified provider object.
    static Mac getInstance(string algorithm, Provider provider)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.mac, algorithm, provider);
        return new Mac(newMacSpi(service), service.provider, algorithm);
    }

    /// The provider of this `Mac` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return provider;
    }

    /// The length of the MAC in bytes.
    final int getMacLength()
    {
        return SpiAccess.macLength(spi);
    }

    /// Initializes this `Mac` object with the given key.
    final void init(Key key)
    {
        SpiAccess.initialize(spi, key, null);
        initialized = true;
    }

    /// Initializes this `Mac` object with the given key and algorithm parameters.
    final void init(Key key, AlgorithmParameterSpec params)
    {
        SpiAccess.initialize(spi, key, params);
        initialized = true;
    }

    /// Processes the given byte.
    final void update(byte input)
    {
        requireInitialized();
        SpiAccess.update(spi, input);
    }

    /// Processes the given array of bytes; a null array is ignored.
    final void update(byte[] input)
    {
        requireInitialized();
        if (input !is null)
            SpiAccess.update(spi, input, 0, cast(int) input.length);
    }

    /// Processes the first `len` bytes in `input`, starting at `offset` inclusive.
    final void update(byte[] input, int offset, int len)
    {
        requireInitialized();
        if (input !is null)
        {
            if (offset < 0 || len > cast(long) input.length - offset || len < 0)
                throw new IllegalArgumentException("Bad arguments");
            SpiAccess.update(spi, input, offset, len);
        }
    }

    /// Processes the remaining bytes of `input`, from its position to its limit.
    final void update(ByteBuffer input)
    {
        requireInitialized();
        if (input is null)
            throw new IllegalArgumentException("Buffer must not be null");
        SpiAccess.update(spi, input);
    }

    /// Finishes the MAC operation and resets this object for further MACs with the same key.
    final byte[] doFinal()
    {
        requireInitialized();
        auto mac = SpiAccess.doFinal(spi);
        SpiAccess.reset(spi);
        return mac;
    }

    /// Finishes the MAC operation into `output`, starting at `outOffset`.
    final void doFinal(byte[] output, int outOffset)
    {
        requireInitialized();
        const macLen = getMacLength();
        if (output is null || cast(long) output.length - outOffset < macLen)
            throw new ShortBufferException("Cannot store MAC in output buffer");
        auto mac = doFinal();
        output[outOffset .. outOffset + macLen] = mac[0 .. macLen];
    }

    /// Processes `input` and finishes the MAC operation.
    final byte[] doFinal(byte[] input)
    {
        requireInitialized();
        update(input);
        return doFinal();
    }

    /// Resets this `Mac` object for further MACs with the same key.
    final void reset()
    {
        SpiAccess.reset(spi);
    }

    /// An independent copy with the same algorithm, provider, key and state.
    Mac clone()
    {
        import flint.javax.crypto.internal.macs : EngineMacSpi;

        auto engine = cast(EngineMacSpi) spi;
        if (engine is null)
        {
            import flint.java.lang.clonenotsupportedexception : CloneNotSupportedException;

            spi.clone(); // MacSpi.clone: CloneNotSupportedException unless the SPI overrides it
            throw new CloneNotSupportedException();
        }
        auto copy = new Mac(engine.copy(), provider, algorithm);
        copy.initialized = initialized;
        return copy;
    }

    private void requireInitialized() const
    {
        if (!initialized)
            throw new IllegalStateException("MAC not initialized");
    }
}

// MacSpi's engine methods are protected, and D's protected has no package access: Mac reaches them through a
// subclass's static members, as Java's javax.crypto package does.
private abstract class SpiAccess : MacSpi
{
    static int macLength(MacSpi spi)
    {
        return spi.engineGetMacLength();
    }

    static void initialize(MacSpi spi, Key key, AlgorithmParameterSpec params)
    {
        spi.engineInit(key, params);
    }

    static void update(MacSpi spi, byte input)
    {
        spi.engineUpdate(input);
    }

    static void update(MacSpi spi, byte[] input, int offset, int len)
    {
        spi.engineUpdate(input, offset, len);
    }

    static void update(MacSpi spi, ByteBuffer input)
    {
        spi.engineUpdate(input);
    }

    static byte[] doFinal(MacSpi spi)
    {
        return spi.engineDoFinal();
    }

    static void reset(MacSpi spi)
    {
        spi.engineReset();
    }
}

// The engine's MacSpi for a table row.
private MacSpi newMacSpi(Service service)
{
    import flint.javax.crypto.internal.macs : EngineMacSpi;

    return new EngineMacSpi(service.entry);
}

version (unittest) private string hex(scope const(byte)[] bytes) pure
{
    enum digits = "0123456789abcdef";
    string text;
    foreach (value; bytes)
        text ~= [digits[(value >> 4) & 15], digits[value & 15]];
    return text;
}

@("Mac: RFC 4231 HMAC-SHA-256 and HMAC-SHA-512 test vectors")
unittest
{
    import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

    version (FlintNativeOpenssl)
    {
        auto mac = Mac.getInstance("HmacSHA256");
        assert(mac.getAlgorithm() == "HmacSHA256" && mac.getMacLength() == 32);
        assert(mac.getProvider().getName() == "SunJCE");
        auto key = new byte[20];
        key[] = 0x0b;
        mac.init(new SecretKeySpec(key, "HmacSHA256"));
        assert(hex(mac.doFinal(cast(
                byte[]) "Hi There".dup)) == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");
        // doFinal resets: the same input gives the same MAC.
        mac.update(cast(byte[]) "Hi ".dup);
        auto copy = mac.clone();
        mac.update(cast(byte[]) "There".dup);
        assert(hex(mac.doFinal()) == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");
        copy.update(cast(byte[]) "There".dup);
        assert(hex(copy.doFinal()) == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");

        auto jefe = Mac.getInstance("1.2.840.113549.2.9", "SunJCE");
        jefe.init(new SecretKeySpec(cast(byte[]) "Jefe".dup, "HmacSHA256"));
        assert(hex(jefe.doFinal(cast(byte[]) "what do ya want for nothing?".dup))
                == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");

        auto sha512 = Mac.getInstance("hmacsha512");
        sha512.init(new SecretKeySpec(key, "HmacSHA512"));
        foreach (b; cast(byte[]) "Hi There".dup)
            sha512.update(b);
        auto output = new byte[70];
        sha512.doFinal(output, 6);
        assert(hex(output[6 .. $]) == "87aa7cdea5ef619d4ff0b4241a1d6cb02379f4e2ce4ec2787ad0b305"
                ~ "45e17cdedaa833b7d6b8a702038b274eaea3f4e4be9d914eeb61f1702e696c203a126854");
    }
}

@("Mac: Java's exceptions")
unittest
{
    import flint.java.lang.nullpointerexception : NullPointerException;
    import flint.java.security.invalidkeyexception : InvalidKeyException;
    import flint.java.security.nosuchproviderexception : NoSuchProviderException;
    import std.exception : collectException;

    assert(collectException!NullPointerException(Mac.getInstance(null)).msg == "null algorithm name");
    assert(collectException!NoSuchAlgorithmException(Mac.getInstance("HmacFoo"))
            .msg == "Algorithm HmacFoo not available");
    assert(collectException!NoSuchAlgorithmException(Mac.getInstance("HmacSHA256", "SUN"))
            .msg == "no such algorithm: HmacSHA256 for provider SUN");
    assert(collectException!NoSuchProviderException(Mac.getInstance("HmacSHA256", "BC")).msg == "no such provider: BC");
    version (FlintNativeOpenssl)
    {
        auto mac = Mac.getInstance("HmacSHA1");
        assert(collectException!IllegalStateException(mac.doFinal()).msg == "MAC not initialized");
        assert(collectException!InvalidKeyException(mac.init(null)).msg == "Secret key expected");
        import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;

        mac.init(new SecretKeySpec([1, 2, 3], "HmacSHA1"));
        assert(collectException!IllegalArgumentException(mac.update([1, 2], 1, 2)).msg == "Bad arguments");
        assert(collectException!ShortBufferException(mac.doFinal(new byte[19], 0))
                .msg == "Cannot store MAC in output buffer");
    }
}
