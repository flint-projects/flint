/*
 * Copyright (c) 2016, 2022, Oracle and/or its affiliates. All rights reserved.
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
// DrbgParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.DrbgParameters`.
module flint.java.security.drbgparameters;

import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.DrbgParameters sha256:b3c3d2f9bed1e8d6a95713fc717aa191202050acc8e2b3e20d20887ecc772336
/// This class specifies the parameters used by a DRBG (Deterministic Random Bit Generator). According to <a
/// href="https://nvlpubs.nist.gov/nistpubs/SpecialPublications/NIST.SP.800-90Ar1.pdf"> NIST Special Publication 800-90A
/// Revision 1, Recommendation for Random Number Generation Using Deterministic Random Bit Generators</a> (800-90Ar1),
/// <blockquote> A DRBG is based on a DRBG mechanism as specified in this Recommendation and includes a source of
/// randomness. A DRBG mechanism uses an algorithm (i.e., a DRBG algorithm) that produces a sequence of bits from an
/// initial value that is determined by a seed that is determined from the output of the randomness source."
/// </blockquote> The 800-90Ar1 specification allows for a variety of DRBG implementation choices, such as: an entropy
/// source, a DRBG mechanism (for example, Hash_DRBG), a DRBG algorithm (for example, SHA-256 for Hash_DRBG and AES-256
/// for CTR_DRBG. Please note that it is not the algorithm used in `SecureRandom.getInstance`, which we will call a
/// SecureRandom algorithm below), optional features, including prediction resistance and reseeding supports, highest
/// security strength. These choices are set in each implementation and are not directly managed by the `SecureRandom`
/// API. Check your DRBG provider's documentation to find an appropriate implementation for the situation. On the other
/// hand, the 800-90Ar1 specification does have some configurable options, such as: required security strength, if
/// prediction resistance is required, personalization string and additional input. A DRBG instance can be instantiated
/// with parameters from an `DrbgParameters.Instantiation` object and other information (for example, the nonce, which
/// is not managed by this API). This maps to the `Instantiate_function` defined in NIST SP 800-90Ar1. A DRBG instance
/// can be reseeded with parameters from a `DrbgParameters.Reseed` object. This maps to the `Reseed_function` defined in
/// NIST SP 800-90Ar1. Calling `SecureRandom.reseed()` is equivalent to calling
/// `SecureRandom.reseed(SecureRandomParameters)` with the effective instantiated prediction resistance flag (as
/// returned by `SecureRandom.getParameters()`) with no additional input. A DRBG instance generates data with additional
/// parameters from a `DrbgParameters.NextBytes` object. This maps to the `Generate_function` defined in NIST SP
/// 800-90Ar1. Calling `SecureRandom.nextBytes(byte[])` is equivalent to calling `SecureRandomParameters)` with the
/// effective instantiated strength and prediction resistance flag (as returned by `SecureRandom.getParameters()`) with
/// no additional input. A DRBG should be implemented as a subclass of `SecureRandomSpi`. It is recommended that the
/// implementation contain the 1-arg `constructor` that takes a `DrbgParameters.Instantiation` argument. If implemented
/// this way, this implementation can be chosen by any `SecureRandom.getInstance()` method. If it is chosen by a
/// `SecureRandom.getInstance()` with a `SecureRandomParameters` parameter, the parameter is passed into this
/// constructor. If it is chosen by a `SecureRandom.getInstance()` without a `SecureRandomParameters` parameter, the
/// constructor is called with a `null` argument and the implementation should choose its own parameters. Its
/// `SecureRandom.getParameters()` must always return a non-null effective `DrbgParameters.Instantiation` object that
/// reflects how the DRBG is actually instantiated. A caller can use this information to determine whether a
/// `SecureRandom` object is a DRBG and what features it supports. Please note that the returned value does not
/// necessarily equal to the `DrbgParameters.Instantiation` object passed into the `SecureRandom.getInstance()` call.
/// For example, the requested capability can be `DrbgParameters.Capability.NONE` but the effective value can be
/// `DrbgParameters.Capability.RESEED_ONLY` if the implementation supports reseeding. The implementation must implement
/// the `SecureRandomParameters)` method which takes a `DrbgParameters.NextBytes` parameter. Unless the result of
/// `SecureRandom.getParameters()` has its `capability` being `NONE`, it must implement
/// `SecureRandomSpi.engineReseed(SecureRandomParameters)` which takes a `DrbgParameters.Reseed` parameter. On the other
/// hand, if a DRBG implementation does not contain a constructor that has an `DrbgParameters.Instantiation` argument
/// (not recommended), it can only be chosen by a `SecureRandom.getInstance()` without a `SecureRandomParameters`
/// parameter, but will not be chosen if a `getInstance` method with a `SecureRandomParameters` parameter is called. If
/// implemented this way, its `SecureRandom.getParameters()` must return `null`, and it does not need to implement
/// either `SecureRandomParameters)` or `SecureRandomSpi.engineReseed(SecureRandomParameters)`. A DRBG might reseed
/// itself automatically if the seed period is bigger than the maximum seed life defined by the DRBG mechanism. A DRBG
/// implementation should support serialization and deserialization by retaining the configuration and effective
/// parameters, but the internal state must not be serialized and the deserialized object must be reinstantiated.
/// Examples: <blockquote> SecureRandom drbg; byte[] buffer = new byte[32]; // Any DRBG is OK drbg =
/// SecureRandom.getInstance("DRBG"); drbg.nextBytes(buffer); SecureRandomParameters params = drbg.getParameters(); if
/// (params instanceof DrbgParameters.Instantiation) { DrbgParameters.Instantiation ins = (DrbgParameters.Instantiation)
/// params; if (ins.getCapability().supportsReseeding()) { drbg.reseed(); } } // The following call requests a weak DRBG
/// instance. It is only // guaranteed to support 112 bits of security strength. drbg = SecureRandom.getInstance("DRBG",
/// DrbgParameters.instantiation(112, NONE, null)); // Both the next two calls will likely fail, because drbg could be
/// // instantiated with a smaller strength with no prediction resistance // support. drbg.nextBytes(buffer,
/// DrbgParameters.nextBytes(256, false, "more".getBytes())); drbg.nextBytes(buffer, DrbgParameters.nextBytes(112, true,
/// "more".getBytes())); // The following call requests a strong DRBG instance, with a // personalization string. If it
/// successfully returns an instance, // that instance is guaranteed to support 256 bits of security strength // with
/// prediction resistance available. drbg = SecureRandom.getInstance("DRBG", DrbgParameters.instantiation( 256,
/// PR_AND_RESEED, "hello".getBytes())); // Prediction resistance is not requested in this single call, // but an
/// additional input is used. drbg.nextBytes(buffer, DrbgParameters.nextBytes(-1, false, "more".getBytes())); // Same
/// for this call. drbg.reseed(DrbgParameters.reseed(false, "extra".getBytes())); </blockquote>
class DrbgParameters
{
    private this() pure nothrow @nogc
    {
        // port:translated java.security.DrbgParameters#<init>():
    }

    // port:pending java.security.DrbgParameters#instantiation(int,Capability,byte[]): type java.security.DrbgParameters.Instantiation is not mapped to a D symbol

    // port:pending java.security.DrbgParameters#nextBytes(int,boolean,byte[]): type java.security.DrbgParameters.NextBytes is not mapped to a D symbol

    // port:pending java.security.DrbgParameters#reseed(boolean,byte[]): type java.security.DrbgParameters.Reseed is not mapped to a D symbol

    // port:pending java.security.DrbgParameters.Capability: a nested enum (R13)

    // port:pending java.security.DrbgParameters.Instantiation: a nested class (R13)

    // port:pending java.security.DrbgParameters.NextBytes: a nested class (R13)

    // port:pending java.security.DrbgParameters.Reseed: a nested class (R13)
}

@("port:oracle java.security.DrbgParameters#<init>()")
unittest
{
    new DrbgParameters();
}
// port:end
