/*
 * Copyright (c) 1997, 2024, Oracle and/or its affiliates. All rights reserved.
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
// SignedObject.java
// Modified by the Flint authors.

/// The Java type `java.security.SignedObject`.
module flint.java.security.signedobject;

import flint.engine.aot.any : Any;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;
import flint.java.security.signature : Signature;
import flint.java.internal.nullcheck : throwNullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.SignedObject sha256:89014a7b82d0557b4c78abd2f2bc984585ce573b3a5356b726e8d89ac82355f0
/// `SignedObject` is a class for the purpose of creating authentic runtime objects whose integrity cannot be
/// compromised without being detected. More specifically, a `SignedObject` contains another Serializable object, the
/// (to-be-)signed object and its signature. The signed object is a "deep copy" (in serialized form) of an original
/// object. Once the copy is made, further manipulation of the original object has no side effect on the copy. The
/// underlying signing algorithm is designated by the Signature object passed to the constructor and the `verify`
/// method. A typical usage for signing is the following: `Signature signingEngine = Signature.getInstance(algorithm,
/// provider); SignedObject so = new SignedObject(myobject, signingKey, signingEngine);` A typical usage for
/// verification is the following (having received SignedObject `so`): `Signature verificationEngine =
/// Signature.getInstance(algorithm, provider); if (so.verify(publickey, verificationEngine)) try { Object myobj =
/// so.getObject();` catch (java.lang.ClassNotFoundException e) {}; } Several points are worth noting. First, there is
/// no need to initialize the signing or verification engine, as it will be re-initialized inside the constructor and
/// the `verify` method. Secondly, for verification to succeed, the specified public key must be the public key
/// corresponding to the private key used to generate the `SignedObject`. More importantly, for flexibility reasons, the
/// constructor and `verify` method allow for customized signature engines, which can implement signature algorithms
/// that are not installed formally as part of a crypto provider. However, it is crucial that the programmer writing the
/// verifier code be aware what `Signature` engine is being used, as its own implementation of the `verify` method is
/// invoked to verify a signature. In other words, a malicious `Signature` may choose to always return true on
/// verification in an attempt to bypass a security check. The signature algorithm can be, among others, the NIST
/// standard DSA, using DSA and SHA-256. The algorithm is specified using the same convention as that for signatures.
/// The DSA algorithm using the SHA-256 message digest algorithm can be specified, for example, as "SHA256withDSA". In
/// the case of RSA the signing algorithm could be specified as, for example, "SHA256withRSA". The algorithm name must
/// be specified, as there is no default. The name of the Cryptography Package Provider is designated also by the
/// Signature parameter to the constructor and the `verify` method. If the provider is not specified, the default
/// provider is used. Each installation can be configured to use a particular provider as default. Potential
/// applications of `SignedObject` include: It can be used internally to any Java runtime as an unforgeable
/// authorization token -- one that can be passed around without the fear that the token can be maliciously modified
/// without being detected. It can be used to sign and serialize data/object for storage outside the Java runtime (e.g.,
/// storing critical access control data on disk). Nested SignedObjects can be used to construct a logical sequence of
/// signatures, resembling a chain of authorization and delegation.
final class SignedObject
{
    private byte[] content;
    private byte[] signature;
    private string thealgorithm;

    /// Retrieves the encapsulated object. The encapsulated object is de-serialized before it is returned.
    Any getObject()
    {
        // port:body java.security.SignedObject#getObject()
        assert(0, "port:body java.security.SignedObject#getObject()");
        // port:end-body
    }

    /// Retrieves the signature on the signed object, in the form of a byte array.
    byte[] getSignature() pure nothrow
    {
        // port:translated java.security.SignedObject#getSignature(): B1 B3 B12 B31
        return signature.dup;
    }

    /// Retrieves the name of the signature algorithm.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.thealgorithm;
    }

    /// Verifies that the signature in this `SignedObject` is the valid signature for the object stored inside, with the
    /// given verification key, using the designated verification engine.
    bool verify(PublicKey verificationKey, Signature verificationEngine)
    {
        // port:translated java.security.SignedObject#verify(PublicKey,Signature): B1 B3 B12 B22 B31
        if (verificationEngine is null)
            throwNullPointerException();
        verificationEngine.initVerify(verificationKey);
        if (verificationEngine is null)
            throwNullPointerException();
        verificationEngine.update(content.dup);
        if (verificationEngine is null)
            throwNullPointerException();
        return verificationEngine.verify(signature.dup);
    }

    private void sign(PrivateKey signingKey, Signature signingEngine)
    {
        // port:translated java.security.SignedObject#sign(PrivateKey,Signature): B3 B9 B12 B22 B31
        if (signingEngine is null)
            throwNullPointerException();
        signingEngine.initSign(signingKey);
        if (signingEngine is null)
            throwNullPointerException();
        signingEngine.update(content.dup);
        if (signingEngine is null)
            throwNullPointerException();
        signature = signingEngine.sign();
        if (signingEngine is null)
            throwNullPointerException();
        thealgorithm = signingEngine.getAlgorithm();
    }

    // port:pending java.security.SignedObject#<init>(Serializable,PrivateKey,Signature): type java.io.Serializable is not mapped to a D symbol

    // port:pending java.security.SignedObject#readObject(ObjectInputStream): type java.io.ObjectInputStream is excluded (jvm-platform)
}
// port:end
