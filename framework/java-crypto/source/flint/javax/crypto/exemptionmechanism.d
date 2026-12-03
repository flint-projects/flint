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
import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.lang.runtimeexception : IllegalStateException;
import flint.java.security.key : Key;
import flint.java.security.provider : Provider;
import flint.java.internal.nullcheck : throwNullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.ExemptionMechanism sha256:b0c280c3eb55f80ec62550331b47ecfd9dcc7b53cbfc016971497b356192f58b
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

    /// Returns an `ExemptionMechanism` object that implements the specified exemption mechanism algorithm. This method
    /// traverses the list of registered security providers, starting with the most preferred provider. A new
    /// `ExemptionMechanism` object encapsulating the `ExemptionMechanismSpi` implementation from the first provider
    /// that supports the specified algorithm is returned. Note that the list of registered providers may be retrieved
    /// via the `Security.getProviders()` method.
    static ExemptionMechanism getInstance(string algorithm)
    {
        // port:body javax.crypto.ExemptionMechanism#getInstance(String)
        assert(0, "port:body javax.crypto.ExemptionMechanism#getInstance(String)");
        // port:end-body
    }

    /// Returns an `ExemptionMechanism` object that implements the specified exemption mechanism algorithm. A new
    /// `ExemptionMechanism` object encapsulating the `ExemptionMechanismSpi` implementation from the specified provider
    /// is returned. The specified provider must be registered in the security provider list. Note that the list of
    /// registered providers may be retrieved via the `Security.getProviders()` method.
    static ExemptionMechanism getInstance(string algorithm, string provider)
    {
        // port:body javax.crypto.ExemptionMechanism#getInstance(String,String)
        assert(0, "port:body javax.crypto.ExemptionMechanism#getInstance(String,String)");
        // port:end-body
    }

    /// Returns an `ExemptionMechanism` object that implements the specified exemption mechanism algorithm. A new
    /// `ExemptionMechanism` object encapsulating the `ExemptionMechanismSpi` implementation from the specified provider
    /// object is returned. Note that the specified provider object does not have to be registered in the provider list.
    static ExemptionMechanism getInstance(string algorithm, Provider provider)
    {
        // port:body javax.crypto.ExemptionMechanism#getInstance(String,Provider)
        assert(0, "port:body javax.crypto.ExemptionMechanism#getInstance(String,Provider)");
        // port:end-body
    }

    /// Returns the provider of this `ExemptionMechanism` object.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns whether the result blob has been generated successfully by this exemption mechanism. The method also
    /// makes sure that the key passed in is the same as the one this exemption mechanism used in initializing and
    /// generating phases.
    final bool isCryptoAllowed(Key key)
    {
        // port:body javax.crypto.ExemptionMechanism#isCryptoAllowed(Key)
        assert(0, "port:body javax.crypto.ExemptionMechanism#isCryptoAllowed(Key)");
        // port:end-body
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
            throw new IllegalArgumentException("Input size must be equal to " ~ "or greater than zero");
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
        // port:body javax.crypto.ExemptionMechanism#init(Key)
        assert(0, "port:body javax.crypto.ExemptionMechanism#init(Key)");
        // port:end-body
    }

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is `null`, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    final void init(Key key, AlgorithmParameterSpec params)
    {
        // port:body javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameterSpec)
        assert(0, "port:body javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameterSpec)");
        // port:end-body
    }

    /// Initializes this exemption mechanism with a key and a set of algorithm parameters. If this exemption mechanism
    /// requires any algorithm parameters and `params` is `null`, the underlying exemption mechanism implementation is
    /// supposed to generate the required parameters itself (using provider-specific default values); in the case that
    /// algorithm parameters must be specified by the caller, an `InvalidAlgorithmParameterException` is raised.
    final void init(Key key, AlgorithmParameters params)
    {
        // port:body javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameters)
        assert(0, "port:body javax.crypto.ExemptionMechanism#init(Key,AlgorithmParameters)");
        // port:end-body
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
}
// port:end
