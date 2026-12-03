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
// CertPath.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CertPath`.
module flint.java.security.cert.certpath;

import flint.java.security.cert.certificate : Certificate;
import flint.java.util.iterator : Iterator;
import flint.java.lang.javaobject : JavaObject;
import flint.engine.aot.any : Any;
import flint.java.util.list : List;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CertPath sha256:a7d92204e172ec743074b4cafd369ba0b09cb63072670e36407613f99629c7a6
/// An immutable sequence of certificates (a certification path). This is an abstract class that defines the methods
/// common to all `CertPath`s. Subclasses can handle different kinds of certificates (X.509, PGP, etc.). All `CertPath`
/// objects have a type, a list of `Certificate`s, and one or more supported encodings. Because the `CertPath` class is
/// immutable, a `CertPath` cannot change in any externally visible way after being constructed. This stipulation
/// applies to all public fields and methods of this class and any added or overridden by subclasses. The type is a
/// `String` that identifies the type of `Certificate`s in the certification path. For each certificate `cert` in a
/// certification path `certPath`, `cert.getType().equals(certPath.getType())` must be `true`. The list of
/// `Certificate`s is an ordered `List` of zero or more `Certificate`s. This `List` and all of the `Certificate`s
/// contained in it must be immutable. Each `CertPath` object must support one or more encodings so that the object can
/// be translated into a byte array for storage or transmission to other parties. Preferably, these encodings should be
/// well-documented standards (such as PKCS#7). One of the encodings supported by a `CertPath` is considered the default
/// encoding. This encoding is used if no encoding is explicitly requested (for the `getEncoded()` method, for
/// instance). All `CertPath` objects are also `Serializable`. `CertPath` objects are resolved into an alternate
/// `CertPathRep` object during serialization. This allows a `CertPath` object to be serialized into an equivalent
/// representation regardless of its underlying implementation. `CertPath` objects can be created with a
/// `CertificateFactory` or they can be returned by other classes, such as a `CertPathBuilder`. By convention, X.509
/// `CertPath`s (consisting of `X509Certificate`s), are ordered starting with the target certificate and ending with a
/// certificate issued by the trust anchor. That is, the issuer of one certificate is the subject of the following one.
/// The certificate representing the `TrustAnchor` should not be included in the certification path. Unvalidated X.509
/// `CertPath`s may not follow these conventions. PKIX `CertPathValidator`s will detect any departure from these
/// conventions that cause the certification path to be invalid and throw a `CertPathValidatorException`. Every
/// implementation of the Java platform is required to support the following standard `CertPath` encodings: `PKCS7`
/// `PkiPath` These encodings are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#certpath-encodings"> CertPath Encodings section</a> of the Java
/// Security Standard Algorithm Names Specification. Consult the release documentation for your implementation to see if
/// any other encodings are supported. Concurrent Access All `CertPath` objects must be thread-safe. That is, multiple
/// threads may concurrently invoke the methods defined in this class on a single `CertPath` object (or more than one)
/// with no ill effects. This is also true for the `List` returned by `CertPath.getCertificates`. Requiring `CertPath`
/// objects to be immutable and thread-safe allows them to be passed around to various pieces of code without worrying
/// about coordinating access. Providing this thread-safety is generally not difficult, since the `CertPath` and `List`
/// objects in question are immutable.
abstract class CertPath
{
    mixin JavaObject;

    private string type;

    /// Creates a `CertPath` of the specified type. This constructor is protected because most users should use a
    /// `CertificateFactory` to create `CertPath`s.
    protected this(string type)
    {
        this.type = type;
    }

    /// Returns the type of `Certificate`s in this certification path. This is the same string that would be returned by
    /// `cert.getType()` for all `Certificate`s in the certification path.
    string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns an iteration of the encodings supported by this certification path, with the default encoding first.
    /// Attempts to modify the returned `Iterator` via its `remove` method result in an `UnsupportedOperationException`.
    abstract Iterator!string getEncodings();

    /// Compares this certification path for equality with the specified object. Two `CertPath`s are equal if and only
    /// if their types are equal and their certificate `List`s (and by implication the `Certificate`s in those `List`s)
    /// are equal. A `CertPath` is never equal to an object that is not a `CertPath`. This algorithm is implemented by
    /// this method. If it is overridden, the behavior specified here must be maintained.
    bool equals(Object other)
    {
        // port:body java.security.cert.CertPath#equals(Object)
        assert(0, "port:body java.security.cert.CertPath#equals(Object)");
        // port:end-body
    }

    /// Returns the hashcode for this certification path. The hash code of a certification path is defined to be the
    /// result of the following calculation: `hashCode = path.getType().hashCode(); hashCode = 31*hashCode +
    /// path.getCertificates().hashCode();` This ensures that `path1.equals(path2)` implies that
    /// `path1.hashCode()==path2.hashCode()` for any two certification paths, `path1` and `path2`, as required by the
    /// general contract of `Object.hashCode`.
    int hashCode()
    {
        // port:body java.security.cert.CertPath#hashCode()
        assert(0, "port:body java.security.cert.CertPath#hashCode()");
        // port:end-body
    }

    /// Returns a string representation of this certification path. This calls the `toString` method on each of the
    /// `Certificate`s in the path.
    override string toString()
    {
        // port:body java.security.cert.CertPath#toString()
        assert(0, "port:body java.security.cert.CertPath#toString()");
        // port:end-body
    }

    /// Returns the encoded form of this certification path, using the default encoding.
    abstract byte[] getEncoded();

    /// Returns the encoded form of this certification path, using the specified encoding.
    abstract byte[] getEncoded(string encoding);

    /// Returns the list of certificates in this certification path. The `List` returned must be immutable and
    /// thread-safe.
    abstract List!(Certificate) getCertificates();

    /// Replaces the `CertPath` to be serialized with a `CertPathRep` object containing the `Certificate` type and
    /// encoded bytes of the `CertPath`.
    protected Any writeReplace()
    {
        // port:body java.security.cert.CertPath#writeReplace()
        assert(0, "port:body java.security.cert.CertPath#writeReplace()");
        // port:end-body
    }

    // port:pending java.security.cert.CertPath.CertPathRep: a nested class (R13)
}
// port:end
