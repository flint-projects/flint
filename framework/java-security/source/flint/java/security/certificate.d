/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Certificate.java
// Modified by the Flint authors.

/// The Java type `java.security.Certificate`.
module flint.java.security.certificate;

import flint.java.security.publickey : PublicKey;
import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.Certificate sha256:e32dce830dc935b0ff750e2b648072dac71795eb106bbad372da7552438bcf99
/// This is an interface of abstract methods for managing a variety of identity certificates. An identity certificate is
/// a guarantee by a principal that a public key is that of another principal. (A principal represents an entity such as
/// an individual user, a group, or a corporation.) In particular, this interface is intended to be a common abstraction
/// for constructs that have different formats but important common uses. For example, different types of certificates,
/// such as X.509 certificates and PGP certificates, share general certificate functionality (the need to encode and
/// decode certificates) and some types of information, such as a public key, the principal whose key it is, and the
/// guarantor guaranteeing that the public key is that of the specified principal. So an implementation of X.509
/// certificates and an implementation of PGP certificates can both utilize the `Certificate` interface, even though
/// their formats and additional types and amounts of information stored are different. Important: This interface is
/// useful for cataloging and grouping objects sharing certain common uses. It does not have any semantics of its own.
/// In particular, a `Certificate` object does not make any statement as to the validity of the binding. It is the duty
/// of the application implementing this interface to verify the certificate and satisfy itself of its validity.
deprecated("since 1.2") interface Certificate
{
    /// Returns the key of the principal-key pair being guaranteed by the guarantor.
    PublicKey getPublicKey();

    /// Encodes the certificate to an output stream in a format that can be decoded by the `decode` method.
    void encode(OutputStream stream);

    /// Decodes a certificate from an input stream. The format should be that returned by `getFormat` and produced by
    /// `encode`.
    void decode(InputStream stream);

    /// Returns the name of the coding format. This is used as a hint to find an appropriate parser. It could be
    /// "X.509", "PGP", etc. This is the format produced and understood by the `encode` and `decode` methods.
    string getFormat();

    /// Returns a string that represents the contents of the certificate.
    string toString(bool detailed);

    // port:pending java.security.Certificate#getGuarantor(): type java.security.Principal is not mapped to a D symbol

    // port:pending java.security.Certificate#getPrincipal(): type java.security.Principal is not mapped to a D symbol
}
// port:end
