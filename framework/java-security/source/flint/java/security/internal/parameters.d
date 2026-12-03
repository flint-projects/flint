// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The `AlgorithmParameters` engine's registration: the implementations of the table's `AlgorithmParameters` rows and
the cipher hooks that use them.

SunJCE's cipher parameters (AES, GCM, ChaCha20-Poly1305) take the `javax.crypto.spec` specs, which flint:java-crypto
declares and flint:java-security can't import (java-crypto depends on it). They are also opt-in (D-JDK-17): about
20 KB of DER, hex dump and parameter code that a program using `Cipher` only through specs never needs. A
composition root registers them with `flint.javax.crypto.parameters.registerCipherParameters()`, which publishes a
`ParametersEngine` here: one process-wide slot holding immutable functions, as the locale engine's (D-JDK-12). No
ServiceLoader, no class-name construction (AGENTS.md). Unregistered, `AlgorithmParameters.getInstance` finds no
implementation for those rows and throws Java's `NoSuchAlgorithmException`, and `Cipher.getParameters()` is null.
+/
module flint.java.security.internal.parameters;

import flint.conc.slot : ProcessSlot;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.algorithmparametersspi : AlgorithmParametersSpi;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

/// The registered cipher parameters engine; never changed once published.
final class ParametersEngine
{
    /// The SPI of an `AlgorithmParameters` table row, or null for a row it doesn't implement.
    AlgorithmParametersSpi function(immutable(Algorithm)* entry) @safe newSpi;
    /// `Cipher.getParameters()`: SunJCE's parameters of kind `kind` (`Kind.ivParameters`, `gcmParameters` or
    /// `chacha20Poly1305Parameters`) for `iv` and, for GCM, a tag length in bits.
    AlgorithmParameters function(Kind kind, byte[] iv, int tagBits) @safe parametersOf;
    /// `Cipher.init(..., params, ...)`: the spec a cipher of `cipher` kind reads from `params`, or SunJCE's
    /// `InvalidAlgorithmParameterException`.
    AlgorithmParameterSpec function(Kind cipher, AlgorithmParameters params) @safe specOf;

    /// The engine of these functions.
    this(typeof(newSpi) newSpi, typeof(parametersOf) parametersOf, typeof(specOf) specOf) pure nothrow @nogc
    {
        this.newSpi = newSpi;
        this.parametersOf = parametersOf;
        this.specOf = specOf;
    }
}

private shared ProcessSlot!ParametersEngine registered;

/// Publish the cipher parameters engine; the first registration stays.
void registerParametersEngine(ParametersEngine engine) nothrow
in (engine !is null)
{
    registered.setIfAbsent(engine);
}

/// The registered engine, or null.
ParametersEngine parametersEngine() nothrow @nogc
{
    return registered.get();
}

/// A new SPI for `entry`, or null when no registered engine implements it.
AlgorithmParametersSpi newParametersSpi(immutable(Algorithm)* entry)
{
    auto engine = registered.get();
    return engine is null || entry is null ? null : engine.newSpi(entry);
}
