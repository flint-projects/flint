/*
 * Copyright (c) 2000, 2022, Oracle and/or its affiliates. All rights reserved.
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
// PKIXCertPathChecker.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.PKIXCertPathChecker`.
module flint.java.security.cert.pkixcertpathchecker;

import flint.java.security.cert.certpathchecker : CertPathChecker;
import flint.java.security.cert.certificate : Certificate;
import flint.engine.aot.any : Any;
import flint.java.util.set : Set;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.PKIXCertPathChecker sha256:be88a1cc462130b43777ca4be9befa66ce74f3ce7445100a8220c7f5d33342e9
/// An abstract class that performs one or more checks on an `X509Certificate`. A concrete implementation of the
/// `PKIXCertPathChecker` class can be created to extend the PKIX certification path validation algorithm. For example,
/// an implementation may check for and process a critical private extension of each certificate in a certification
/// path. Instances of `PKIXCertPathChecker` are passed as parameters using the `setCertPathCheckers` or
/// `addCertPathChecker` methods of the `PKIXParameters` and `PKIXBuilderParameters` class. Each of the
/// `PKIXCertPathChecker`s `check` methods will be called, in turn, for each certificate processed by a PKIX
/// `CertPathValidator` or `CertPathBuilder` implementation. A `PKIXCertPathChecker` may be called multiple times on
/// successive certificates in a certification path. Concrete subclasses are expected to maintain any internal state
/// that may be necessary to check successive certificates. The `init` method is used to initialize the internal state
/// of the checker so that the certificates of a new certification path may be checked. A stateful implementation must
/// override the `clone` method if necessary in order to allow a PKIX `CertPathBuilder` to efficiently backtrack and try
/// other paths. In these situations, the `CertPathBuilder` is able to restore prior path validation states by restoring
/// the cloned `PKIXCertPathChecker`s. The order in which the certificates are presented to the `PKIXCertPathChecker`
/// may be either in the forward direction (from target to most-trusted CA) or in the reverse direction (from
/// most-trusted CA to target). A `PKIXCertPathChecker` implementation must support reverse checking (the ability to
/// perform its checks when it is presented with certificates in the reverse direction) and may support forward checking
/// (the ability to perform its checks when it is presented with certificates in the forward direction). The
/// `isForwardCheckingSupported` method indicates whether forward checking is supported. Additional input parameters
/// required for executing the check may be specified through constructors of concrete implementations of this class.
/// Concurrent Access Unless otherwise specified, the methods defined in this class are not thread-safe. Multiple
/// threads that need to access a single object concurrently should synchronize amongst themselves and provide the
/// necessary locking. Multiple threads each manipulating separate objects need not synchronize.
abstract class PKIXCertPathChecker : CertPathChecker
{
    /// Default constructor.
    protected this()
    {
    }

    /// Initializes the internal state of this `PKIXCertPathChecker`. The `forward` flag specifies the order that
    /// certificates will be passed to the `check` method (forward or reverse). A `PKIXCertPathChecker` must support
    /// reverse checking and may support forward checking.
    abstract void init(bool forward);

    /// Indicates if forward checking is supported. Forward checking refers to the ability of the `PKIXCertPathChecker`
    /// to perform its checks when certificates are presented to the `check` method in the forward direction (from
    /// target to most-trusted CA).
    abstract bool isForwardCheckingSupported();

    /// Returns an immutable `Set` of X.509 certificate extensions that this `PKIXCertPathChecker` supports (i.e.
    /// recognizes, is able to process), or `null` if no extensions are supported. Each element of the set is a `String`
    /// representing the Object Identifier (OID) of the X.509 extension that is supported. The OID is represented by a
    /// set of nonnegative integers separated by periods. All X.509 certificate extensions that a `PKIXCertPathChecker`
    /// might possibly be able to process should be included in the set.
    abstract Set!(string) getSupportedExtensions();

    /// Performs the check(s) on the specified certificate using its internal state and removes any critical extensions
    /// that it processes from the specified collection of OID strings that represent the unresolved critical
    /// extensions. The certificates are presented in the order specified by the `init` method.
    abstract void check(Certificate cert, Collection!(string) unresolvedCritExts);

    /// {@inheritDoc} This implementation calls `check(cert, java.util.Collections.<String>emptySet())`.
    void check(Certificate cert)
    {
        // port:body java.security.cert.PKIXCertPathChecker#check(Certificate)
        assert(0, "port:body java.security.cert.PKIXCertPathChecker#check(Certificate)");
        // port:end-body
    }

    /// Returns a clone of this object. Calls the `Object.clone()` method. All subclasses which maintain state must
    /// support and override this method, if necessary.
    Any clone()
    {
        // port:body java.security.cert.PKIXCertPathChecker#clone()
        assert(0, "port:body java.security.cert.PKIXCertPathChecker#clone()");
        // port:end-body
    }
}
// port:end
