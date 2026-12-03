/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// SecureRandomSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.SecureRandomSpi`.
module flint.java.security.securerandomspi;

import flint.java.security.securerandomparameters : SecureRandomParameters;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.SecureRandomSpi sha256:2feb4a57566556604c31f4744ad37c00443d1735c2e2bfdd3c58ab2f8b1994ad
/// This class defines the Service Provider Interface (SPI) for the `SecureRandom` class. All the abstract methods in
/// this class must be implemented by each service provider who wishes to supply the implementation of a
/// cryptographically strong pseudo-random number generator.
abstract class SecureRandomSpi
{
    /// Constructor without a parameter.
    this() pure nothrow @nogc
    {
        // port:translated java.security.SecureRandomSpi#<init>():
    }

    /// Constructor with a parameter.
    protected this(SecureRandomParameters params) pure nothrow @nogc
    {
        // port:translated java.security.SecureRandomSpi#<init>(SecureRandomParameters):
    }

    /// Reseeds this random object with the given seed. The seed supplements, rather than replaces, the existing seed.
    /// Thus, repeated calls are guaranteed never to reduce randomness.
    protected abstract void engineSetSeed(byte[] seed);

    /// Generates a user-specified number of random bytes. Some random number generators can only generate a limited
    /// amount of random bytes per invocation. If the size of `bytes` is greater than this limit, the implementation
    /// should invoke its generation process multiple times to completely fill the buffer before returning from this
    /// method.
    protected abstract void engineNextBytes(byte[] bytes);

    /// Generates a user-specified number of random bytes with additional parameters. Some random number generators can
    /// only generate a limited amount of random bytes per invocation. If the size of `bytes` is greater than this
    /// limit, the implementation should invoke its generation process multiple times to completely fill the buffer
    /// before returning from this method.
    protected void engineNextBytes(byte[] bytes, SecureRandomParameters params)
    {
        // port:translated java.security.SecureRandomSpi#engineNextBytes(byte[],SecureRandomParameters): B11
        throw new UnsupportedOperationException();
    }

    /// Returns the given number of seed bytes. This call may be used to seed other random number generators.
    protected abstract byte[] engineGenerateSeed(int numBytes);

    /// Reseeds this random object with entropy input read from its entropy source with additional parameters. If this
    /// method is called by `SecureRandom.reseed()`, `params` will be `null`. Do not override this method if the
    /// implementation does not support reseeding.
    protected void engineReseed(SecureRandomParameters params)
    {
        // port:translated java.security.SecureRandomSpi#engineReseed(SecureRandomParameters): B11
        throw new UnsupportedOperationException();
    }

    /// Returns the effective `SecureRandomParameters` for this `SecureRandom` instance.
    protected SecureRandomParameters engineGetParameters()
    {
        // port:translated java.security.SecureRandomSpi#engineGetParameters(): B1 B2
        return null;
    }

    // port:pending java.security.SecureRandomSpi#toString(): the body is not written yet (--strip-pending)
}

@("port:oracle java.security.SecureRandomSpi#engineGetParameters()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, SecureRandomSpi)];
    storage[] = __traits(initSymbol, SecureRandomSpi)[];
    auto self = cast(SecureRandomSpi) storage.ptr; // no constructor: the body never reads it
    assert(self.SecureRandomSpi.engineGetParameters() is null);
}

@("port:oracle java.security.SecureRandomSpi#engineReseed(SecureRandomParameters)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SecureRandomSpi)];
    storage[] = __traits(initSymbol, SecureRandomSpi)[];
    auto self = cast(SecureRandomSpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.SecureRandomSpi.engineReseed(cast(SecureRandomParameters) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
}
// port:end
