/*
 * Copyright (c) 2000, 2019, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// CertPathValidatorSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPathValidatorSpi`.
module flint.java.security.cert.certpathvalidatorspi;

import flint.java.security.cert.certpathchecker : CertPathChecker;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.security.cert.certpath : CertPath;
import flint.java.security.cert.certpathparameters : CertPathParameters;
import flint.java.security.cert.certpathvalidatorresult : CertPathValidatorResult;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPathValidatorSpi sha256:de4926089ce3193d1a3de0700411ca35dd03442ef97e754fda8957f14ee18de3
/// The Service Provider Interface (SPI) for the `CertPathValidator` class. All `CertPathValidator` implementations must
/// include a class (the SPI class) that extends this class (`CertPathValidatorSpi`) and implements all of its methods.
/// In general, instances of this class should only be accessed through the `CertPathValidator` class. For details, see
/// the Java Cryptography Architecture. Concurrent Access Instances of this class need not be protected against
/// concurrent access from multiple threads. Threads that need to access a single `CertPathValidatorSpi` instance
/// concurrently should synchronize amongst themselves and provide the necessary locking before calling the wrapping
/// `CertPathValidator` object. However, implementations of `CertPathValidatorSpi` may still encounter concurrency
/// issues, since multiple threads each manipulating a different `CertPathValidatorSpi` instance need not synchronize.
abstract class CertPathValidatorSpi
{
    /// Validates the specified certification path using the specified algorithm parameter set. The `CertPath` specified
    /// must be of a type that is supported by the validation algorithm, otherwise an
    /// `InvalidAlgorithmParameterException` will be thrown. For example, a `CertPathValidator` that implements the PKIX
    /// algorithm validates `CertPath` objects of type X.509.
    abstract CertPathValidatorResult engineValidate(CertPath certPath, CertPathParameters params);

    /// Returns a `CertPathChecker` that this implementation uses to check the revocation status of certificates. A PKIX
    /// implementation returns objects of type `PKIXRevocationChecker`. The primary purpose of this method is to allow
    /// callers to specify additional input parameters and options specific to revocation checking. See the class
    /// description of `CertPathValidator` for an example. This method was added to version 1.8 of the Java Platform
    /// Standard Edition. In order to maintain backwards compatibility with existing service providers, this method
    /// cannot be abstract and by default throws an `UnsupportedOperationException`.
    CertPathChecker engineGetRevocationChecker()
    {
        // port:translated java.security.cert.CertPathValidatorSpi#engineGetRevocationChecker(): B11
        throw new UnsupportedOperationException();
    }
}

@("port:oracle java.security.cert.CertPathValidatorSpi#engineGetRevocationChecker()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, CertPathValidatorSpi)];
    storage[] = __traits(initSymbol, CertPathValidatorSpi)[];
    auto self = cast(CertPathValidatorSpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.CertPathValidatorSpi.engineGetRevocationChecker());
        assert(threw!UnsupportedOperationException(thrown));
    }
}
// port:end
