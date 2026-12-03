/*
 * Copyright (c) 2003, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/spec/
// PSource.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.PSource`.
module flint.javax.crypto.spec.psource;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.PSource sha256:c9b547a839828323b9aa50325d1552b17aeab59b628b677e17a050651333fb15
/// This class specifies the source for encoding input P in OAEP Padding, as defined in the <a
/// href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. PSourceAlgorithm ::= AlgorithmIdentifier {
/// {PKCS1PSourceAlgorithms} } where PKCS1PSourceAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-pSpecified PARAMETERS
/// EncodingParameters }, ... -- Allows for future expansion -- } EncodingParameters ::= OCTET STRING(SIZE(0..MAX))
class PSource
{
    private string pSrcName;

    /// Constructs a source of the encoding input P for OAEP padding as defined in the PKCS #1 standard using the
    /// specified PSource algorithm.
    protected this(string pSrcName)
    {
        // port:body javax.crypto.spec.PSource#<init>(String)
        assert(0, "port:body javax.crypto.spec.PSource#<init>(String)");
        // port:end-body
    }

    /// Returns the PSource algorithm name.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.pSrcName;
    }

    // port:pending javax.crypto.spec.PSource.PSpecified: a nested class (R13)
}
// port:end
