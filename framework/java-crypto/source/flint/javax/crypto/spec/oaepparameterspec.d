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
// OAEPParameterSpec.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.spec.OAEPParameterSpec`.
module flint.javax.crypto.spec.oaepparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.javax.crypto.spec.psource : PSource;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.spec.OAEPParameterSpec sha256:92ce502cee839295f680900f199670dd7eb11610830ec2d78bdb9ef1008e3037
/// This class specifies the set of parameters used with OAEP Padding, as defined in the <a
/// href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. Its ASN.1 definition in PKCS#1 standard is
/// described below: RSAES-OAEP-params ::= SEQUENCE { hashAlgorithm [0] HashAlgorithm DEFAULT sha1, maskGenAlgorithm [1]
/// MaskGenAlgorithm DEFAULT mgf1SHA1, pSourceAlgorithm [2] PSourceAlgorithm DEFAULT pSpecifiedEmpty } where
/// HashAlgorithm ::= AlgorithmIdentifier { {OAEP-PSSDigestAlgorithms} } MaskGenAlgorithm ::= AlgorithmIdentifier {
/// {PKCS1MGFAlgorithms} } PSourceAlgorithm ::= AlgorithmIdentifier { {PKCS1PSourceAlgorithms} }
/// OAEP-PSSDigestAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-sha1 PARAMETERS NULL }| { OID id-sha224 PARAMETERS NULL
/// }| { OID id-sha256 PARAMETERS NULL }| { OID id-sha384 PARAMETERS NULL }| { OID id-sha512 PARAMETERS NULL }| { OID
/// id-sha512-224 PARAMETERS NULL }| { OID id-sha512-256 PARAMETERS NULL }, ... -- Allows for future expansion -- }
/// PKCS1MGFAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-mgf1 PARAMETERS HashAlgorithm }, ... -- Allows for future
/// expansion -- } PKCS1PSourceAlgorithms ALGORITHM-IDENTIFIER ::= { { OID id-pSpecified PARAMETERS EncodingParameters
/// }, ... -- Allows for future expansion -- } EncodingParameters ::= OCTET STRING(SIZE(0..MAX))
class OAEPParameterSpec : AlgorithmParameterSpec
{
    private string mdName;
    private string mgfName;
    private AlgorithmParameterSpec mgfSpec;
    private PSource pSrc;

    /// Constructs a parameter set for OAEP padding as defined in the PKCS #1 standard using the specified message
    /// digest algorithm `mdName`, mask generation function algorithm `mgfName`, parameters for the mask generation
    /// function `mgfSpec`, and source of the encoding input P `pSrc`.
    this(string mdName, string mgfName, AlgorithmParameterSpec mgfSpec, PSource pSrc)
    {
        // port:body javax.crypto.spec.OAEPParameterSpec#<init>(String,String,AlgorithmParameterSpec,PSource)
        if (mdName is null)
            throw new NullPointerException("digest algorithm is null");
        if (mgfName is null)
            throw new NullPointerException("mask generation function algorithm is null");
        if (pSrc is null)
            throw new NullPointerException("source of the encoding input is null");
        this.mdName = mdName;
        this.mgfName = mgfName;
        this.mgfSpec = mgfSpec;
        this.pSrc = pSrc;
        // port:end-body
    }

    /// Returns the message digest algorithm name.
    string getDigestAlgorithm() const pure nothrow @nogc
    {
        return this.mdName;
    }

    /// Returns the mask generation function algorithm name.
    string getMGFAlgorithm() const pure nothrow @nogc
    {
        return this.mgfName;
    }

    /// Returns the parameters for the mask generation function.
    AlgorithmParameterSpec getMGFParameters() pure nothrow @nogc
    {
        return this.mgfSpec;
    }

    /// Returns the source of encoding input P.
    PSource getPSource() pure nothrow @nogc
    {
        return this.pSrc;
    }

    // port:pending javax.crypto.spec.OAEPParameterSpec#DEFAULT: a constant whose initializer is not a literal
}

@("port:oracle javax.crypto.spec.OAEPParameterSpec#<init>(String,String,AlgorithmParameterSpec,PSource)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new OAEPParameterSpec("", "",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("a", "a",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("abc", "abc",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("ABC", "ABC",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("a-b", "a-b",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rwx", "rwx",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rw-r--r--", "rw-r--r--",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("0", "0",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("123", "123",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("-1", "-1",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec(" ", " ",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\U0001F600", "\U0001F600",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\uFFFD", "\uFFFD",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("digest algorithm is null",
                "digest algorithm is null", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("mask generation function ",
                "mask generation function ", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("algorithm is null",
                "algorithm is null", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("source of the encoding input ",
                "source of the encoding input ", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("is null", "is null",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("-1", "a-b",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("mask generation function ",
                "mask generation function ", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\uFFFD", "0",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("a", "algorithm is null",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("mask generation function ", "rwx",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("ABC", "a-b",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rw-r--r--", "-1",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("", "",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\u00E9t\u00E9", "abc",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("algorithm is null", "rw-r--r--",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rwx", "\U0001F600",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("123", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rwx", "algorithm is null",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("source of the encoding input ", "0",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("a", "0",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\U0001F600", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rwx", "algorithm is null",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("0", "ABC",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\uFFFD", "a-b",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("\U0001F600", "abc",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("rw-r--r--", "ABC",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("abc", "\U0001F600",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("abc", "abc",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("a", " ",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("123", "rwx",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("source of the encoding input ",
                "\u00E9t\u00E9", cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("0", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("-1", "digest algorithm is null",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(new OAEPParameterSpec("ABC", " ",
                cast(AlgorithmParameterSpec) null, cast(PSource) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
