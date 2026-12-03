/*
 * Copyright (c) 2003, 2023, Oracle and/or its affiliates. All rights reserved.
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
// CodeSigner.java
// Modified by the Flint authors.

/// The Java type `java.security.CodeSigner`.
module flint.java.security.codesigner;

import flint.java.security.cert.certpath : CertPath;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.timestamp : Timestamp;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.CodeSigner sha256:cc623c28e66537946c3dec8a307f96377a7bf532951d9d807165e015a83619b6
/// This class encapsulates information about a code signer. It is immutable.
final class CodeSigner
{
    mixin JavaObject;

    private CertPath signerCertPath;
    private Timestamp timestamp;
    private int myhash = -1;

    /// Constructs a `CodeSigner` object.
    this(CertPath signerCertPath, Timestamp timestamp) pure
    {
        // port:translated java.security.CodeSigner#<init>(CertPath,Timestamp): B2 B3 B5 B7 B9 B11
        if (signerCertPath is null)
        {
            throw new NullPointerException();
        }
        this.signerCertPath = signerCertPath;
        this.timestamp = timestamp;
    }

    /// Returns the signer's certificate path.
    CertPath getSignerCertPath() pure nothrow @nogc
    {
        return this.signerCertPath;
    }

    /// Returns the signature timestamp.
    Timestamp getTimestamp() pure nothrow @nogc
    {
        return this.timestamp;
    }

    /// Returns the hash code value for this code signer. The hash code is generated using the signer's certificate path
    /// and the timestamp, if present.
    int hashCode()
    {
        // port:body java.security.CodeSigner#hashCode()
        assert(0, "port:body java.security.CodeSigner#hashCode()");
        // port:end-body
    }

    /// Tests for equality between the specified object and this code signer. Two code signers are considered equal if
    /// their signer certificate paths are equal and if their timestamps are equal, if present in both.
    bool equals(Object other)
    {
        // port:body java.security.CodeSigner#equals(Object)
        assert(0, "port:body java.security.CodeSigner#equals(Object)");
        // port:end-body
    }

    /// Returns a string describing this code signer.
    override string toString()
    {
        // port:body java.security.CodeSigner#toString()
        assert(0, "port:body java.security.CodeSigner#toString()");
        // port:end-body
    }

    // port:pending java.security.CodeSigner#readObject(ObjectInputStream): type java.io.ObjectInputStream is excluded (jvm-platform)
}
// port:end
