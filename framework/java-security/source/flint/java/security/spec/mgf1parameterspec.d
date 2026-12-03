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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/spec/
// MGF1ParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.MGF1ParameterSpec`.
module flint.java.security.spec.mgf1parameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.MGF1ParameterSpec sha256:2c1094a7bc82325748bd0b489a4404bdaadfd53a8a02e0bdb90b8f7b6ebdace7
/// This class specifies the set of parameters used with mask generation function MGF1 in OAEP Padding and RSASSA-PSS
/// signature scheme, as defined in the <a href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. Its
/// ASN.1 definition in PKCS#1 standard is described below: PKCS1MGFAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-mgf1
/// PARAMETERS HashAlgorithm }, ... -- Allows for future expansion -- } where HashAlgorithm ::= AlgorithmIdentifier {
/// {OAEP-PSSDigestAlgorithms} } OAEP-PSSDigestAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-sha1 PARAMETERS NULL }| {
/// OID id-sha224 PARAMETERS NULL }| { OID id-sha256 PARAMETERS NULL }| { OID id-sha384 PARAMETERS NULL }| { OID
/// id-sha512 PARAMETERS NULL }| { OID id-sha512-224 PARAMETERS NULL }| { OID id-sha512-256 PARAMETERS NULL }, ... --
/// Allows for future expansion -- }
class MGF1ParameterSpec : AlgorithmParameterSpec
{
    private string mdName;

    /// Constructs a parameter set for mask generation function MGF1 as defined in the PKCS #1 standard.
    this(string mdName)
    {
        // port:body java.security.spec.MGF1ParameterSpec#<init>(String)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (mdName is null)
            throw new NullPointerException("digest algorithm is null");
        this.mdName = mdName;
        // port:end-body
    }

    /// Returns the algorithm name of the message digest used by the mask generation function.
    string getDigestAlgorithm() const pure nothrow @nogc
    {
        return this.mdName;
    }

    override string toString()
    {
        // port:body java.security.spec.MGF1ParameterSpec#toString()
        return "MGF1ParameterSpec[hashAlgorithm=" ~ mdName ~ "]";
        // port:end-body
    }

    // port:pending java.security.spec.MGF1ParameterSpec#SHA1: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA224: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA256: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA384: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA3_224: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA3_256: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA3_384: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA3_512: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA512: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA512_224: a constant whose initializer is not a literal

    // port:pending java.security.spec.MGF1ParameterSpec#SHA512_256: a constant whose initializer is not a literal
}

@("port:oracle java.security.spec.MGF1ParameterSpec#<init>(String)")
unittest
{
    {
        auto made = new MGF1ParameterSpec("");
        assert(made.getDigestAlgorithm() == "");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=]");
    }
    {
        auto made = new MGF1ParameterSpec("a");
        assert(made.getDigestAlgorithm() == "a");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=a]");
    }
    {
        auto made = new MGF1ParameterSpec("abc");
        assert(made.getDigestAlgorithm() == "abc");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=abc]");
    }
    {
        auto made = new MGF1ParameterSpec("ABC");
        assert(made.getDigestAlgorithm() == "ABC");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=ABC]");
    }
    {
        auto made = new MGF1ParameterSpec("a-b");
        assert(made.getDigestAlgorithm() == "a-b");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=a-b]");
    }
    {
        auto made = new MGF1ParameterSpec("rwx");
        assert(made.getDigestAlgorithm() == "rwx");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=rwx]");
    }
    {
        auto made = new MGF1ParameterSpec("rw-r--r--");
        assert(made.getDigestAlgorithm() == "rw-r--r--");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=rw-r--r--]");
    }
    {
        auto made = new MGF1ParameterSpec("0");
        assert(made.getDigestAlgorithm() == "0");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=0]");
    }
    {
        auto made = new MGF1ParameterSpec("123");
        assert(made.getDigestAlgorithm() == "123");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=123]");
    }
    {
        auto made = new MGF1ParameterSpec("-1");
        assert(made.getDigestAlgorithm() == "-1");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=-1]");
    }
    {
        auto made = new MGF1ParameterSpec(" ");
        assert(made.getDigestAlgorithm() == " ");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm= ]");
    }
    {
        auto made = new MGF1ParameterSpec("\u00E9t\u00E9");
        assert(made.getDigestAlgorithm() == "\u00E9t\u00E9");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=\u00E9t\u00E9]");
    }
    {
        auto made = new MGF1ParameterSpec("\U0001F600");
        assert(made.getDigestAlgorithm() == "\U0001F600");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=\U0001F600]");
    }
    {
        auto made = new MGF1ParameterSpec("\uFFFD");
        assert(made.getDigestAlgorithm() == "\uFFFD");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=\uFFFD]");
    }
    {
        auto made = new MGF1ParameterSpec("digest algorithm is null");
        assert(made.getDigestAlgorithm() == "digest algorithm is null");
        assert(made.toString() == "MGF1ParameterSpec[hashAlgorithm=digest algorithm is null]");
    }
}

@("port:oracle java.security.spec.MGF1ParameterSpec#toString()")
unittest
{
    assert(new MGF1ParameterSpec("").toString() == "MGF1ParameterSpec[hashAlgorithm=]");
    assert(new MGF1ParameterSpec("a").toString() == "MGF1ParameterSpec[hashAlgorithm=a]");
    assert(new MGF1ParameterSpec("abc").toString() == "MGF1ParameterSpec[hashAlgorithm=abc]");
    assert(new MGF1ParameterSpec("ABC").toString() == "MGF1ParameterSpec[hashAlgorithm=ABC]");
    assert(new MGF1ParameterSpec("a-b").toString() == "MGF1ParameterSpec[hashAlgorithm=a-b]");
    assert(new MGF1ParameterSpec("rwx").toString() == "MGF1ParameterSpec[hashAlgorithm=rwx]");
    assert(new MGF1ParameterSpec("rw-r--r--").toString() == "MGF1ParameterSpec[hashAlgorithm=rw-r--r--]");
    assert(new MGF1ParameterSpec("0").toString() == "MGF1ParameterSpec[hashAlgorithm=0]");
    assert(new MGF1ParameterSpec("123").toString() == "MGF1ParameterSpec[hashAlgorithm=123]");
    assert(new MGF1ParameterSpec("-1").toString() == "MGF1ParameterSpec[hashAlgorithm=-1]");
    assert(new MGF1ParameterSpec(" ").toString() == "MGF1ParameterSpec[hashAlgorithm= ]");
    assert(new MGF1ParameterSpec("\u00E9t\u00E9").toString() == "MGF1ParameterSpec[hashAlgorithm=\u00E9t\u00E9]");
    assert(new MGF1ParameterSpec("\U0001F600").toString() == "MGF1ParameterSpec[hashAlgorithm=\U0001F600]");
    assert(new MGF1ParameterSpec("\uFFFD").toString() == "MGF1ParameterSpec[hashAlgorithm=\uFFFD]");
    {
        auto receiver = new MGF1ParameterSpec("MGF1ParameterSpec[hashAlgorithm=");
        assert(receiver.toString() == "MGF1ParameterSpec[hashAlgorithm=MGF1ParameterSpec[hashAlgorithm=]");
    }
    assert(new MGF1ParameterSpec("]").toString() == "MGF1ParameterSpec[hashAlgorithm=]]");
}
// port:end
