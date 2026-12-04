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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// ExemptionMechanism.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.ExemptionMechanism`.
module flint.javax.crypto.exemptionmechanism;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.javax.crypto.exemptionmechanismspi : ExemptionMechanismSpi;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.security.key : Key;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.ExemptionMechanism sha256:d72f80c88a0fcde4d8a2484770a216d5c4c0dd9d3e5d19c140539e9e4dc07f70
/// This class provides the functionality of an exemption mechanism, examples of which are key recovery, key weakening,
/// and key escrow. Applications or applets that use an exemption mechanism may be granted stronger encryption
/// capabilities than those which don't.
class ExemptionMechanism
{
    private Provider provider;
    private ExemptionMechanismSpi exmechSpi;
    private string mechanism;
    private bool done = false;
    private bool initialized = false;
    private Key keyStored = null;

    /// Creates an `ExemptionMechanism` object.
    protected this(ExemptionMechanismSpi exmechSpi, Provider provider, string mechanism)
    {
        this.exmechSpi = exmechSpi;
        this.provider = provider;
        this.mechanism = mechanism;
    }

    /// Returns the exemption mechanism name of this `ExemptionMechanism` object. This is the same name that was
    /// specified in one of the `getInstance` calls that created this `ExemptionMechanism` object.
    final string getName() const pure nothrow @nogc
    {
        return this.mechanism;
    }

    /// Returns the provider of this `ExemptionMechanism` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the length in bytes that an output buffer would need to be in order to hold the result of the next
    /// `genExemptionBlob` operation, given the input length `inputLen` (in bytes). The actual output length of the next
    /// `genExemptionBlob` call may be smaller than the length returned by this method.
    final int getOutputSize(int inputLen)
    {
        // port:translated javax.crypto.ExemptionMechanism#getOutputSize(int): B1 B2 B3 B5 B7 B11 B12 B19 B22
        if (!initialized)
        {
            throw new IllegalStateException("ExemptionMechanism not initialized");
        }
        if (inputLen < 0)
        {
            throw new IllegalArgumentException("Input size must be equal to or greater than zero");
        }
        if (exmechSpi is null)
            throwNullPointerException();
        return ExemptionMechanismSpiAccess.engineGetOutputSize(exmechSpi, inputLen);
    }

    /// Initializes this exemption mechanism with a key. If this exemption mechanism requires any algorithm parameters
    /// that cannot be derived from the given `key`, the underlying exemption mechanism implementation is supposed to
    /// generate the required parameters itself (using provider-specific default values); in the case that algorithm
    /// parameters must be specified by the caller, an `InvalidKeyException` is raised.
    final void init(Key key)
    {
        // port:translated javax.crypto.ExemptionMechanism#init(Key): B2 B3 B9 B12 B22
        done = false;
        initialized = false;
        keyStored = key;
        if (exmechSpi is null)
            throwNullPointerException();
        ExemptionMechanismSpiAccess.engineInit(exmechSpi, key);
        initialized = true;
    }

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is `null`, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    final void init(Key key, AlgorithmParameterSpec params)
    {
        // port:translated javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameterSpec): B2 B3 B9 B12 B22
        done = false;
        initialized = false;
        keyStored = key;
        if (exmechSpi is null)
            throwNullPointerException();
        ExemptionMechanismSpiAccess.engineInit(exmechSpi, key, params);
        initialized = true;
    }

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is `null`, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    final void init(Key key, AlgorithmParameters params)
    {
        // port:translated javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameters): B2 B3 B9 B12 B22
        done = false;
        initialized = false;
        keyStored = key;
        if (exmechSpi is null)
            throwNullPointerException();
        ExemptionMechanismSpiAccess.engineInit(exmechSpi, key, params);
        initialized = true;
    }

    /// Generates the exemption mechanism key blob.
    final byte[] genExemptionBlob()
    {
        // port:translated javax.crypto.ExemptionMechanism#genExemptionBlob(): B1 B2 B3 B5 B7 B8 B9 B11 B12 B22
        if (!initialized)
        {
            throw new IllegalStateException("ExemptionMechanism not initialized");
        }
        if (exmechSpi is null)
            throwNullPointerException();
        byte[] blob = ExemptionMechanismSpiAccess.engineGenExemptionBlob(exmechSpi);
        done = true;
        return blob;
    }

    /// Generates the exemption mechanism key blob, and stores the result in the `output` buffer. If the `output` buffer
    /// is too small to hold the result, a `ShortBufferException` is thrown. In this case, repeat this call with a
    /// larger output buffer. Use `getOutputSize` to determine how big the output buffer should be.
    final int genExemptionBlob(byte[] output)
    {
        // port:translated javax.crypto.ExemptionMechanism#genExemptionBlob(byte[]): B1 B2 B3 B5 B7 B8 B9 B11 B12 B22
        if (!initialized)
        {
            throw new IllegalStateException("ExemptionMechanism not initialized");
        }
        if (exmechSpi is null)
            throwNullPointerException();
        int n = ExemptionMechanismSpiAccess.engineGenExemptionBlob(exmechSpi, output, 0);
        done = true;
        return n;
    }

    /// Generates the exemption mechanism key blob, and stores the result in the `output` buffer, starting at
    /// `outputOffset` inclusive. If the `output` buffer is too small to hold the result, a `ShortBufferException` is
    /// thrown. In this case, repeat this call with a larger output buffer. Use `getOutputSize` to determine how big the
    /// output buffer should be.
    final int genExemptionBlob(byte[] output, int outputOffset)
    {
        // port:translated javax.crypto.ExemptionMechanism#genExemptionBlob(byte[],int): B1 B2 B3 B5 B7 B8 B9 B11 B12 B22
        if (!initialized)
        {
            throw new IllegalStateException("ExemptionMechanism not initialized");
        }
        if (exmechSpi is null)
            throwNullPointerException();
        int n = ExemptionMechanismSpiAccess.engineGenExemptionBlob(exmechSpi, output, outputOffset);
        done = true;
        return n;
    }

    // port:pending javax.crypto.ExemptionMechanism#getInstance(String): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.ExemptionMechanism#getInstance(String,Provider): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.ExemptionMechanism#getInstance(String,String): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.ExemptionMechanism#isCryptoAllowed(Key): the body is not written yet (--strip-pending)
}

/// R28: Java's same-package access to `ExemptionMechanismSpi`'s protected members, which D's protected doesn't give this module.
private abstract class ExemptionMechanismSpiAccess : ExemptionMechanismSpi
{
    @disable this();

    static byte[] engineGenExemptionBlob(ExemptionMechanismSpi target)
    {
        return target.engineGenExemptionBlob();
    }

    static int engineGenExemptionBlob(ExemptionMechanismSpi target, byte[] a0, int a1)
    {
        return target.engineGenExemptionBlob(a0, a1);
    }

    static int engineGetOutputSize(ExemptionMechanismSpi target, int a0)
    {
        return target.engineGetOutputSize(a0);
    }

    static void engineInit(ExemptionMechanismSpi target, Key a0)
    {
        target.engineInit(a0);
    }

    static void engineInit(ExemptionMechanismSpi target, Key a0, AlgorithmParameterSpec a1)
    {
        target.engineInit(a0, a1);
    }

    static void engineInit(ExemptionMechanismSpi target, Key a0, AlgorithmParameters a1)
    {
        target.engineInit(a0, a1);
    }
}

@("port:oracle javax.crypto.ExemptionMechanism#getOutputSize(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").getOutputSize(0));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a").getOutputSize(1));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").getOutputSize((-1)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ABC").getOutputSize(2));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").getOutputSize(3));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").getOutputSize(7));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").getOutputSize(10));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").getOutputSize(31));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "123").getOutputSize(32));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "-1").getOutputSize(63));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, " ").getOutputSize(64));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getOutputSize(100));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\U0001F600").getOutputSize((-100)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\uFFFD").getOutputSize(255));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ExemptionMechanism not initialized").getOutputSize(256));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "Input size must be equal to ").getOutputSize(1000));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "or greater than zero").getOutputSize(65_535));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").getOutputSize(65_536));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a").getOutputSize(2_147_483_647));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").getOutputSize(int.min));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ABC").getOutputSize(2_147_483_646));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").getOutputSize((-2_147_483_647)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").getOutputSize(305_419_896));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").getOutputSize((-305_419_896)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").getOutputSize(65_535));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").getOutputSize(3));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getOutputSize(63));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "or greater than zero").getOutputSize(int.min));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "123").getOutputSize(32));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").getOutputSize(100));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getOutputSize((-2_147_483_647)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").getOutputSize((-2_147_483_647)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").getOutputSize(64));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\uFFFD").getOutputSize(64));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ExemptionMechanism not initialized").getOutputSize(2));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "Input size must be equal to ").getOutputSize(256));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").getOutputSize(2_147_483_646));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").getOutputSize((-1)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "or greater than zero").getOutputSize(3));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").getOutputSize(2_147_483_647));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").getOutputSize(65_535));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").getOutputSize(63));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").getOutputSize((-1)));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "or greater than zero").getOutputSize(2_147_483_646));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").getOutputSize(0));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").getOutputSize(100));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "-1").getOutputSize(0));
        assert(threw!IllegalStateException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "Input size must be equal to ").getOutputSize(305_419_896));
        assert(threw!IllegalStateException(thrown));
    }
}

@("port:oracle javax.crypto.ExemptionMechanism#init(Key)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ABC").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "123").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "-1").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, " ").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(Key) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameterSpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ABC").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "123").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "-1").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, " ").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(Key) null, cast(AlgorithmParameterSpec) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameters)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "abc").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "ABC").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "a-b").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rwx").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "rw-r--r--").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "0").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "123").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "-1").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, " ").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\u00E9t\u00E9").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\U0001F600").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new ExemptionMechanism(cast(ExemptionMechanismSpi) null,
                cast(Provider) null, "\uFFFD").init(cast(Key) null, cast(AlgorithmParameters) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
