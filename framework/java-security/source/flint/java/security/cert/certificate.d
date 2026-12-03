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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// Certificate.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.Certificate`.
module flint.java.security.cert.certificate;

import flint.java.security.provider : Provider;
import flint.java.security.publickey : PublicKey;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.lang.javaobject : JavaObject;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.Certificate sha256:600b8657c8acb586d8e8ac5d4707e1bd732153a94e52bf12544babbd784adf02
/// Abstract class for managing a variety of identity certificates. An identity certificate is a binding of a principal
/// to a public key which is vouched for by another principal. (A principal represents an entity such as an individual
/// user, a group, or a corporation.) This class is an abstraction for certificates that have different formats but
/// important common uses. For example, different types of certificates, such as X.509 and PGP, share general
/// certificate functionality (like encoding and verifying) and some types of information (like a public key). X.509,
/// PGP, and SDSI certificates can all be implemented by subclassing the Certificate class, even though they contain
/// different sets of information, and they store and retrieve the information in different ways.
abstract class Certificate
{
    private string type;
    private int hash = -1;

    /// Creates a certificate of the specified type.
    protected this(string type)
    {
        this.type = type;
    }

    /// Returns the type of this certificate.
    final string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns the encoded form of this certificate. It is assumed that each certificate type would have only a single
    /// form of encoding; for example, X.509 certificates would be encoded as ASN.1 DER.
    abstract byte[] getEncoded();

    /// Verifies that this certificate was signed using the private key that corresponds to the specified public key.
    abstract void verify(PublicKey key);

    /// Verifies that this certificate was signed using the private key that corresponds to the specified public key.
    /// This method uses the signature verification engine supplied by the specified provider.
    abstract void verify(PublicKey key, string sigProvider);

    /// Verifies that this certificate was signed using the private key that corresponds to the specified public key.
    /// This method uses the signature verification engine supplied by the specified provider. Note that the specified
    /// Provider object does not have to be registered in the provider list. This method was added to version 1.8 of the
    /// Java Platform Standard Edition. In order to maintain backwards compatibility with existing service providers,
    /// this method cannot be `abstract` and by default throws an `UnsupportedOperationException`.
    void verify(PublicKey key, Provider sigProvider)
    {
        // port:translated java.security.cert.Certificate#verify(PublicKey,Provider): B11
        throw new UnsupportedOperationException();
    }

    /// Returns a string representation of this certificate.
    override abstract string toString();

    /// Gets the public key from this certificate.
    abstract PublicKey getPublicKey();

    // port:pending java.security.cert.Certificate#equals(Object): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.Certificate#hashCode(): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.Certificate#writeReplace(): the body is not written yet (--strip-pending)

    // port:pending java.security.cert.Certificate.CertificateRep: a nested class (R13)
}

@("port:oracle java.security.cert.Certificate#verify(PublicKey,Provider)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, Certificate)];
    storage[] = __traits(initSymbol, Certificate)[];
    auto self = cast(Certificate) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.Certificate.verify(cast(PublicKey) null, cast(Provider) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
}
// port:end
