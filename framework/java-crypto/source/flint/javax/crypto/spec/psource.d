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

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.PSource sha256:69c55b07ead2596c5ea0280ff1ee6b485855bb7161dfaa7155ae194c0e98872b
/// This class specifies the source for encoding input P in OAEP Padding, as defined in the <a
/// href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. PSourceAlgorithm ::= AlgorithmIdentifier {
/// {PKCS1PSourceAlgorithms} } where PKCS1PSourceAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-pSpecified PARAMETERS
/// EncodingParameters }, ... -- Allows for future expansion -- } EncodingParameters ::= OCTET STRING(SIZE(0..MAX))
class PSource
{
    private string pSrcName;

    /// Constructs a source of the encoding input P for OAEP padding as defined in the PKCS #1 standard using the
    /// specified PSource algorithm.
    protected this(string pSrcName) pure nothrow @nogc
    {
        // port:translated javax.crypto.spec.PSource#<init>(String): B3 B9 B18
        this.pSrcName = pSrcName;
    }

    /// Returns the PSource algorithm name.
    string getAlgorithm() const pure nothrow @nogc
    {
        return this.pSrcName;
    }

    // port:pending javax.crypto.spec.PSource.PSpecified: a nested class (R13)
}

@("port:oracle javax.crypto.spec.PSource#<init>(String)")
unittest
{
    {
        auto made = new PSource("");
        assert(made.getAlgorithm() == "");
    }
    {
        auto made = new PSource("a");
        assert(made.getAlgorithm() == "a");
    }
    {
        auto made = new PSource("abc");
        assert(made.getAlgorithm() == "abc");
    }
    {
        auto made = new PSource("ABC");
        assert(made.getAlgorithm() == "ABC");
    }
    {
        auto made = new PSource("a-b");
        assert(made.getAlgorithm() == "a-b");
    }
    {
        auto made = new PSource("rwx");
        assert(made.getAlgorithm() == "rwx");
    }
    {
        auto made = new PSource("rw-r--r--");
        assert(made.getAlgorithm() == "rw-r--r--");
    }
    {
        auto made = new PSource("0");
        assert(made.getAlgorithm() == "0");
    }
    {
        auto made = new PSource("123");
        assert(made.getAlgorithm() == "123");
    }
    {
        auto made = new PSource("-1");
        assert(made.getAlgorithm() == "-1");
    }
    {
        auto made = new PSource(" ");
        assert(made.getAlgorithm() == " ");
    }
    {
        auto made = new PSource("\u00E9t\u00E9");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
    }
    {
        auto made = new PSource("\U0001F600");
        assert(made.getAlgorithm() == "\U0001F600");
    }
    {
        auto made = new PSource("\uFFFD");
        assert(made.getAlgorithm() == "\uFFFD");
    }
    {
        auto made = new PSource("pSource algorithm is null");
        assert(made.getAlgorithm() == "pSource algorithm is null");
    }
}
// port:end
