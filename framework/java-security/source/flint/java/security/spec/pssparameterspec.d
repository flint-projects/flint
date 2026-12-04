/*
 * Copyright (c) 2001, 2022, Oracle and/or its affiliates. All rights reserved.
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
// PSSParameterSpec.java
// Modified by the Flint authors.

/// The Java type `java.security.spec.PSSParameterSpec`.
module flint.java.security.spec.pssparameterspec;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.PSSParameterSpec sha256:240afbc7858a8dba7fac11a082cf2c18d64526b82f652dfdeca73a759596e70b
/// This class specifies a parameter spec for the RSASSA-PSS signature scheme, as defined in the <a
/// href="https://tools.ietf.org/rfc/rfc8017.txt">PKCS#1 v2.2</a> standard. Its ASN.1 definition in the PKCS #1 standard
/// is described below: RSASSA-PSS-params ::= SEQUENCE { hashAlgorithm [0] HashAlgorithm DEFAULT sha1, maskGenAlgorithm
/// [1] MaskGenAlgorithm DEFAULT mgf1SHA1, saltLength [2] INTEGER DEFAULT 20, trailerField [3] TrailerField DEFAULT
/// trailerFieldBC(1) } where HashAlgorithm ::= AlgorithmIdentifier { {OAEP-PSSDigestAlgorithms} } MaskGenAlgorithm ::=
/// AlgorithmIdentifier { {PKCS1MGFAlgorithms} } TrailerField ::= INTEGER { trailerFieldBC(1) } OAEP-PSSDigestAlgorithms
/// ALGORITHM-IDENTIFIER ::= { { OID id-sha1 PARAMETERS NULL }| { OID id-sha224 PARAMETERS NULL }| { OID id-sha256
/// PARAMETERS NULL }| { OID id-sha384 PARAMETERS NULL }| { OID id-sha512 PARAMETERS NULL }| { OID id-sha512-224
/// PARAMETERS NULL }| { OID id-sha512-256 PARAMETERS NULL }, ... -- Allows for future expansion -- } PKCS1MGFAlgorithms
/// ALGORITHM-IDENTIFIER ::= { { OID id-mgf1 PARAMETERS HashAlgorithm }, ... -- Allows for future expansion -- }
class PSSParameterSpec : AlgorithmParameterSpec
{
    private string mdName;
    private string mgfName;
    private AlgorithmParameterSpec mgfSpec;
    private int saltLen;
    private int trailerField;
    /// The `TrailerFieldBC` constant as defined in the PKCS #1 standard.
    enum int TRAILER_FIELD_BC = 1;

    /// Creates a new `PSSParameterSpec` as defined in the PKCS #1 standard using the specified message digest, mask
    /// generation function, parameters for mask generation function, salt length, and trailer field values.
    this(string mdName, string mgfName, AlgorithmParameterSpec mgfSpec, int saltLen, int trailerField)
    {
        // port:body java.security.spec.PSSParameterSpec#<init>(String,String,AlgorithmParameterSpec,int,int)
        import flint.java.lang.integer : Integer;
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (mdName is null)
            throw new NullPointerException("digest algorithm is null");
        if (mgfName is null)
            throw new NullPointerException("mask generation function algorithm is null");
        if (saltLen < 0)
            throw new IllegalArgumentException("negative saltLen value: " ~ Integer.toString(saltLen));
        if (trailerField < 0)
            throw new IllegalArgumentException("negative trailerField: " ~ Integer.toString(trailerField));
        this.mdName = mdName;
        this.mgfName = mgfName;
        this.mgfSpec = mgfSpec;
        this.saltLen = saltLen;
        this.trailerField = trailerField;
        // port:end-body
    }

    /// Creates a new `PSSParameterSpec` using the specified salt length and other default values as defined in the PKCS
    /// #1 standard.
    deprecated("since 19") this(int saltLen)
    {
        // port:body java.security.spec.PSSParameterSpec#<init>(int)
        import flint.java.security.spec.mgf1parameterspec : MGF1ParameterSpec;

        this("SHA-1", "MGF1", new MGF1ParameterSpec("SHA-1"), saltLen, TRAILER_FIELD_BC);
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

    /// Returns the salt length in bytes.
    int getSaltLength() const pure nothrow @nogc
    {
        return this.saltLen;
    }

    /// Returns the value for the trailer field.
    int getTrailerField() const pure nothrow @nogc
    {
        return this.trailerField;
    }

    override string toString()
    {
        // port:body java.security.spec.PSSParameterSpec#toString()
        import flint.engine.aot.objects : objectToString;
        import flint.java.lang.integer : Integer;

        return "PSSParameterSpec[" ~ "hashAlgorithm=" ~ mdName ~ ", " ~ "maskGenAlgorithm=" ~ objectToString(
                cast(Object) mgfSpec) ~ ", " ~ "saltLength=" ~ Integer.toString(
                saltLen) ~ ", " ~ "trailerField=" ~ Integer.toString(trailerField) ~ ']';
        // port:end-body
    }

    // port:pending java.security.spec.PSSParameterSpec#DEFAULT: a constant whose initializer is not a literal
}

@("port:oracle java.security.spec.PSSParameterSpec#<init>(String,String,AlgorithmParameterSpec,int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto made = new PSSParameterSpec("", "", cast(AlgorithmParameterSpec) null, 0, 0);
        assert(made.getDigestAlgorithm() == "");
        assert(made.getMGFAlgorithm() == "");
        assert(made.getSaltLength() == 0);
        assert(made.getTrailerField() == 0);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, maskGenAlgorithm=null, saltLength=0, trailerField=0]");
        }
    }
    {
        auto made = new PSSParameterSpec("a", "a", cast(AlgorithmParameterSpec) null, 1, 1);
        assert(made.getDigestAlgorithm() == "a");
        assert(made.getMGFAlgorithm() == "a");
        assert(made.getSaltLength() == 1);
        assert(made.getTrailerField() == 1);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, saltLength=1, trailerField=1]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("abc", "abc",
                cast(AlgorithmParameterSpec) null, (-1), (-1)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("ABC", "ABC", cast(AlgorithmParameterSpec) null, 2, 2);
        assert(made.getDigestAlgorithm() == "ABC");
        assert(made.getMGFAlgorithm() == "ABC");
        assert(made.getSaltLength() == 2);
        assert(made.getTrailerField() == 2);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=ABC, maskGenAlgorithm=null, saltLength=2, trailerField=2]");
        }
    }
    {
        auto made = new PSSParameterSpec("a-b", "a-b", cast(AlgorithmParameterSpec) null, 3, 3);
        assert(made.getDigestAlgorithm() == "a-b");
        assert(made.getMGFAlgorithm() == "a-b");
        assert(made.getSaltLength() == 3);
        assert(made.getTrailerField() == 3);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a-b, maskGenAlgorithm=null, saltLength=3, trailerField=3]");
        }
    }
    {
        auto made = new PSSParameterSpec("rwx", "rwx", cast(AlgorithmParameterSpec) null, 7, 7);
        assert(made.getDigestAlgorithm() == "rwx");
        assert(made.getMGFAlgorithm() == "rwx");
        assert(made.getSaltLength() == 7);
        assert(made.getTrailerField() == 7);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rwx, maskGenAlgorithm=null, saltLength=7, trailerField=7]");
        }
    }
    {
        auto made = new PSSParameterSpec("rw-r--r--", "rw-r--r--", cast(AlgorithmParameterSpec) null, 10, 10);
        assert(made.getDigestAlgorithm() == "rw-r--r--");
        assert(made.getMGFAlgorithm() == "rw-r--r--");
        assert(made.getSaltLength() == 10);
        assert(made.getTrailerField() == 10);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rw-r--r--, "
                    ~ "maskGenAlgorithm=null, saltLength=10, trailerField=10]");
        }
    }
    {
        auto made = new PSSParameterSpec("0", "0", cast(AlgorithmParameterSpec) null, 31, 31);
        assert(made.getDigestAlgorithm() == "0");
        assert(made.getMGFAlgorithm() == "0");
        assert(made.getSaltLength() == 31);
        assert(made.getTrailerField() == 31);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=0, maskGenAlgorithm=null, saltLength=31, trailerField=31]");
        }
    }
    {
        auto made = new PSSParameterSpec("123", "123", cast(AlgorithmParameterSpec) null, 32, 32);
        assert(made.getDigestAlgorithm() == "123");
        assert(made.getMGFAlgorithm() == "123");
        assert(made.getSaltLength() == 32);
        assert(made.getTrailerField() == 32);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=123, maskGenAlgorithm=null, saltLength=32, trailerField=32]");
        }
    }
    {
        auto made = new PSSParameterSpec("-1", "-1", cast(AlgorithmParameterSpec) null, 63, 63);
        assert(made.getDigestAlgorithm() == "-1");
        assert(made.getMGFAlgorithm() == "-1");
        assert(made.getSaltLength() == 63);
        assert(made.getTrailerField() == 63);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=-1, maskGenAlgorithm=null, saltLength=63, trailerField=63]");
        }
    }
    {
        auto made = new PSSParameterSpec(" ", " ", cast(AlgorithmParameterSpec) null, 64, 64);
        assert(made.getDigestAlgorithm() == " ");
        assert(made.getMGFAlgorithm() == " ");
        assert(made.getSaltLength() == 64);
        assert(made.getTrailerField() == 64);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm= , maskGenAlgorithm=null, saltLength=64, trailerField=64]");
        }
    }
    {
        auto made = new PSSParameterSpec("\u00E9t\u00E9", "\u00E9t\u00E9", cast(AlgorithmParameterSpec) null, 100, 100);
        assert(made.getDigestAlgorithm() == "\u00E9t\u00E9");
        assert(made.getMGFAlgorithm() == "\u00E9t\u00E9");
        assert(made.getSaltLength() == 100);
        assert(made.getTrailerField() == 100);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\u00E9t\u00E9, "
                    ~ "maskGenAlgorithm=null, saltLength=100, trailerField=100]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("\U0001F600", "\U0001F600",
                cast(AlgorithmParameterSpec) null, (-100), (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("\uFFFD", "\uFFFD", cast(AlgorithmParameterSpec) null, 255, 255);
        assert(made.getDigestAlgorithm() == "\uFFFD");
        assert(made.getMGFAlgorithm() == "\uFFFD");
        assert(made.getSaltLength() == 255);
        assert(made.getTrailerField() == 255);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\uFFFD, "
                    ~ "maskGenAlgorithm=null, saltLength=255, trailerField=255]");
        }
    }
    {
        auto made = new PSSParameterSpec("digest algorithm is null", "digest algorithm is null",
                cast(AlgorithmParameterSpec) null, 256, 256);
        assert(made.getDigestAlgorithm() == "digest algorithm is null");
        assert(made.getMGFAlgorithm() == "digest algorithm is null");
        assert(made.getSaltLength() == 256);
        assert(made.getTrailerField() == 256);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=digest algorithm is null, "
                    ~ "maskGenAlgorithm=null, saltLength=256, trailerField=256]");
        }
    }
    {
        auto made = new PSSParameterSpec("negative saltLen value: ", "negative saltLen value: ",
                cast(AlgorithmParameterSpec) null, 1000, 1000);
        assert(made.getDigestAlgorithm() == "negative saltLen value: ");
        assert(made.getMGFAlgorithm() == "negative saltLen value: ");
        assert(made.getSaltLength() == 1000);
        assert(made.getTrailerField() == 1000);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=negative saltLen value: , "
                    ~ "maskGenAlgorithm=null, saltLength=1000, trailerField=1000]");
        }
    }
    {
        auto made = new PSSParameterSpec("negative trailerField: ", "negative trailerField: ",
                cast(AlgorithmParameterSpec) null, 65_535, 65_535);
        assert(made.getDigestAlgorithm() == "negative trailerField: ");
        assert(made.getMGFAlgorithm() == "negative trailerField: ");
        assert(made.getSaltLength() == 65_535);
        assert(made.getTrailerField() == 65_535);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=negative trailerField: , "
                    ~ "maskGenAlgorithm=null, saltLength=65535, " ~ "trailerField=65535]");
        }
    }
    {
        auto made = new PSSParameterSpec("", "", cast(AlgorithmParameterSpec) null, 65_536, 65_536);
        assert(made.getDigestAlgorithm() == "");
        assert(made.getMGFAlgorithm() == "");
        assert(made.getSaltLength() == 65_536);
        assert(made.getTrailerField() == 65_536);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, maskGenAlgorithm=null, "
                    ~ "saltLength=65536, trailerField=65536]");
        }
    }
    {
        auto made = new PSSParameterSpec("a", "a", cast(AlgorithmParameterSpec) null, 2_147_483_647, 2_147_483_647);
        assert(made.getDigestAlgorithm() == "a");
        assert(made.getMGFAlgorithm() == "a");
        assert(made.getSaltLength() == 2_147_483_647);
        assert(made.getTrailerField() == 2_147_483_647);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, "
                    ~ "saltLength=2147483647, trailerField=2147483647]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("abc", "abc",
                cast(AlgorithmParameterSpec) null, int.min, int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("ABC", "ABC", cast(AlgorithmParameterSpec) null, 2_147_483_646, 2_147_483_646);
        assert(made.getDigestAlgorithm() == "ABC");
        assert(made.getMGFAlgorithm() == "ABC");
        assert(made.getSaltLength() == 2_147_483_646);
        assert(made.getTrailerField() == 2_147_483_646);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=ABC, "
                    ~ "maskGenAlgorithm=null, saltLength=2147483646, " ~ "trailerField=2147483646]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("a-b", "a-b",
                cast(AlgorithmParameterSpec) null, (-2_147_483_647), (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("rwx", "rwx", cast(AlgorithmParameterSpec) null, 305_419_896, 305_419_896);
        assert(made.getDigestAlgorithm() == "rwx");
        assert(made.getMGFAlgorithm() == "rwx");
        assert(made.getSaltLength() == 305_419_896);
        assert(made.getTrailerField() == 305_419_896);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rwx, "
                    ~ "maskGenAlgorithm=null, saltLength=305419896, " ~ "trailerField=305419896]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("rw-r--r--", "rw-r--r--",
                cast(AlgorithmParameterSpec) null, (-305_419_896), (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("\U0001F600", "0",
                cast(AlgorithmParameterSpec) null, 2_147_483_647, (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("\uFFFD", "\uFFFD", cast(AlgorithmParameterSpec) null, 32, 100);
        assert(made.getDigestAlgorithm() == "\uFFFD");
        assert(made.getMGFAlgorithm() == "\uFFFD");
        assert(made.getSaltLength() == 32);
        assert(made.getTrailerField() == 100);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\uFFFD, "
                    ~ "maskGenAlgorithm=null, saltLength=32, trailerField=100]");
        }
    }
    {
        auto made = new PSSParameterSpec("-1", "a", cast(AlgorithmParameterSpec) null, 65_535, 2);
        assert(made.getDigestAlgorithm() == "-1");
        assert(made.getMGFAlgorithm() == "a");
        assert(made.getSaltLength() == 65_535);
        assert(made.getTrailerField() == 2);
        {
            auto got = made.toString();
            assert(
                    got == "PSSParameterSpec[hashAlgorithm=-1, maskGenAlgorithm=null, "
                    ~ "saltLength=65535, trailerField=2]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("rwx", "",
                cast(AlgorithmParameterSpec) null, (-305_419_896), 1000));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("123", "rwx",
                cast(AlgorithmParameterSpec) null, (-305_419_896), (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("\uFFFD", "123",
                cast(AlgorithmParameterSpec) null, (-100), (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("rwx", "", cast(AlgorithmParameterSpec) null, int.min, 2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("-1", "\uFFFD", cast(AlgorithmParameterSpec) null, 7, 1000);
        assert(made.getDigestAlgorithm() == "-1");
        assert(made.getMGFAlgorithm() == "\uFFFD");
        assert(made.getSaltLength() == 7);
        assert(made.getTrailerField() == 1000);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=-1, maskGenAlgorithm=null, saltLength=7, trailerField=1000]");
        }
    }
    {
        auto made = new PSSParameterSpec("a-b", "a-b", cast(AlgorithmParameterSpec) null, 2, 1000);
        assert(made.getDigestAlgorithm() == "a-b");
        assert(made.getMGFAlgorithm() == "a-b");
        assert(made.getSaltLength() == 2);
        assert(made.getTrailerField() == 1000);
        {
            auto got = made.toString();
            assert(
                    got == "PSSParameterSpec[hashAlgorithm=a-b, "
                    ~ "maskGenAlgorithm=null, saltLength=2, trailerField=1000]");
        }
    }
    {
        auto made = new PSSParameterSpec("a", "123", cast(AlgorithmParameterSpec) null, 32, 1000);
        assert(made.getDigestAlgorithm() == "a");
        assert(made.getMGFAlgorithm() == "123");
        assert(made.getSaltLength() == 32);
        assert(made.getTrailerField() == 1000);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, saltLength=32, trailerField=1000]");
        }
    }
    {
        auto made = new PSSParameterSpec("digest algorithm is null", "0", cast(AlgorithmParameterSpec) null, 1, 100);
        assert(made.getDigestAlgorithm() == "digest algorithm is null");
        assert(made.getMGFAlgorithm() == "0");
        assert(made.getSaltLength() == 1);
        assert(made.getTrailerField() == 100);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=digest algorithm is null, "
                    ~ "maskGenAlgorithm=null, saltLength=1, trailerField=100]");
        }
    }
    {
        auto made = new PSSParameterSpec("\u00E9t\u00E9", "", cast(AlgorithmParameterSpec) null, 64, 1);
        assert(made.getDigestAlgorithm() == "\u00E9t\u00E9");
        assert(made.getMGFAlgorithm() == "");
        assert(made.getSaltLength() == 64);
        assert(made.getTrailerField() == 1);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\u00E9t\u00E9, "
                    ~ "maskGenAlgorithm=null, saltLength=64, trailerField=1]");
        }
    }
    {
        auto made = new PSSParameterSpec("ABC", "a-b", cast(AlgorithmParameterSpec) null, 32, 0);
        assert(made.getDigestAlgorithm() == "ABC");
        assert(made.getMGFAlgorithm() == "a-b");
        assert(made.getSaltLength() == 32);
        assert(made.getTrailerField() == 0);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=ABC, maskGenAlgorithm=null, saltLength=32, trailerField=0]");
        }
    }
    {
        auto made = new PSSParameterSpec("negative saltLen value: ", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, 1000, 32);
        assert(made.getDigestAlgorithm() == "negative saltLen value: ");
        assert(made.getMGFAlgorithm() == "\u00E9t\u00E9");
        assert(made.getSaltLength() == 1000);
        assert(made.getTrailerField() == 32);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=negative saltLen value: , "
                    ~ "maskGenAlgorithm=null, saltLength=1000, trailerField=32]");
        }
    }
    {
        auto made = new PSSParameterSpec("digest algorithm is null", "0", cast(AlgorithmParameterSpec) null, 31, 2);
        assert(made.getDigestAlgorithm() == "digest algorithm is null");
        assert(made.getMGFAlgorithm() == "0");
        assert(made.getSaltLength() == 31);
        assert(made.getTrailerField() == 2);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=digest algorithm is null, "
                    ~ "maskGenAlgorithm=null, saltLength=31, trailerField=2]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec(" ", "\uFFFD",
                cast(AlgorithmParameterSpec) null, (-100), 65_535));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("\U0001F600", "0", cast(AlgorithmParameterSpec) null, 10, 65_536);
        assert(made.getDigestAlgorithm() == "\U0001F600");
        assert(made.getMGFAlgorithm() == "0");
        assert(made.getSaltLength() == 10);
        assert(made.getTrailerField() == 65_536);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\U0001F600, "
                    ~ "maskGenAlgorithm=null, saltLength=10, trailerField=65536]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("123", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, (-1), 65_535));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("\u00E9t\u00E9", "abc", cast(AlgorithmParameterSpec) null, 1, 1);
        assert(made.getDigestAlgorithm() == "\u00E9t\u00E9");
        assert(made.getMGFAlgorithm() == "abc");
        assert(made.getSaltLength() == 1);
        assert(made.getTrailerField() == 1);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\u00E9t\u00E9, "
                    ~ "maskGenAlgorithm=null, saltLength=1, trailerField=1]");
        }
    }
    {
        auto made = new PSSParameterSpec("0", "\u00E9t\u00E9", cast(AlgorithmParameterSpec) null, 3, 2);
        assert(made.getDigestAlgorithm() == "0");
        assert(made.getMGFAlgorithm() == "\u00E9t\u00E9");
        assert(made.getSaltLength() == 3);
        assert(made.getTrailerField() == 2);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=0, maskGenAlgorithm=null, saltLength=3, trailerField=2]");
        }
    }
    {
        auto made = new PSSParameterSpec("a", "\uFFFD", cast(AlgorithmParameterSpec) null, 3, 7);
        assert(made.getDigestAlgorithm() == "a");
        assert(made.getMGFAlgorithm() == "\uFFFD");
        assert(made.getSaltLength() == 3);
        assert(made.getTrailerField() == 7);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, saltLength=3, trailerField=7]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("a-b", "rwx", cast(AlgorithmParameterSpec) null, (-1), 63));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto made = new PSSParameterSpec("a-b", "\U0001F600", cast(AlgorithmParameterSpec) null, 7, 3);
        assert(made.getDigestAlgorithm() == "a-b");
        assert(made.getMGFAlgorithm() == "\U0001F600");
        assert(made.getSaltLength() == 7);
        assert(made.getTrailerField() == 3);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a-b, maskGenAlgorithm=null, saltLength=7, trailerField=3]");
        }
    }
    {
        auto made = new PSSParameterSpec("123", "rw-r--r--", cast(AlgorithmParameterSpec) null, 2, 256);
        assert(made.getDigestAlgorithm() == "123");
        assert(made.getMGFAlgorithm() == "rw-r--r--");
        assert(made.getSaltLength() == 2);
        assert(made.getTrailerField() == 256);
        {
            auto got = made.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=123, maskGenAlgorithm=null, saltLength=2, trailerField=256]");
        }
    }
}

@("port:oracle java.security.spec.PSSParameterSpec#<init>(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto a1 = 0;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 0);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=0, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 1;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 1);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=1, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    assert(threw!IllegalArgumentException(collectException(new PSSParameterSpec((-1)))));
    {
        auto a1 = 2;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 2);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=2, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 3;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 3);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=3, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 7;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 7);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=7, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 10;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 10);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=10, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 31;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 31);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=31, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 32;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 32);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=32, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 63;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 63);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=63, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 64;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 64);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=64, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 100;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 100);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=100, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    assert(threw!IllegalArgumentException(collectException(new PSSParameterSpec((-100)))));
    {
        auto a1 = 255;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 255);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=255, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 256;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 256);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=256, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 1000;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 1000);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=1000, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 65_535;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 65_535);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=65535, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 65_536;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 65_536);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=65536, ";
        want5 ~= "trailerField=1]";
        assert(got5 == want5);
    }
    {
        auto a1 = 2_147_483_647;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 2_147_483_647);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=21474836";
        want5 ~= "47, trailerField=1]";
        assert(got5 == want5);
    }
    assert(threw!IllegalArgumentException(collectException(new PSSParameterSpec(int.min))));
    {
        auto a1 = 2_147_483_646;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 2_147_483_646);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=21474836";
        want5 ~= "46, trailerField=1]";
        assert(got5 == want5);
    }
    assert(threw!IllegalArgumentException(collectException(new PSSParameterSpec((-2_147_483_647)))));
    {
        auto a1 = 305_419_896;
        auto made = new PSSParameterSpec(a1);
        auto got1 = made.getDigestAlgorithm();
        assert(got1 == "SHA-1");
        auto got2 = made.getMGFAlgorithm();
        assert(got2 == "MGF1");
        auto got3 = made.getSaltLength();
        assert(got3 == 305_419_896);
        auto got4 = made.getTrailerField();
        assert(got4 == 1);
        auto got5 = made.toString();
        string want5 = "PSSParameterSpec[hashAlgorithm=SHA-1, ";
        want5 ~= "maskGenAlgorithm=MGF1ParameterSpec[has";
        want5 ~= "hAlgorithm=SHA-1], saltLength=30541989";
        want5 ~= "6, trailerField=1]";
        assert(got5 == want5);
    }
    assert(threw!IllegalArgumentException(collectException(new PSSParameterSpec((-305_419_896)))));
}

@("port:oracle java.security.spec.PSSParameterSpec#toString()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto receiver = new PSSParameterSpec("", "", cast(AlgorithmParameterSpec) null, 0, 0);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, maskGenAlgorithm=null, saltLength=0, trailerField=0]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("a", "a", cast(AlgorithmParameterSpec) null, 1, 1);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, saltLength=1, trailerField=1]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("abc", "abc",
                cast(AlgorithmParameterSpec) null, (-1), (-1)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("ABC", "ABC", cast(AlgorithmParameterSpec) null, 2, 2);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=ABC, maskGenAlgorithm=null, saltLength=2, trailerField=2]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("a-b", "a-b", cast(AlgorithmParameterSpec) null, 3, 3);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a-b, maskGenAlgorithm=null, saltLength=3, trailerField=3]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("rwx", "rwx", cast(AlgorithmParameterSpec) null, 7, 7);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rwx, maskGenAlgorithm=null, saltLength=7, trailerField=7]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("rw-r--r--", "rw-r--r--", cast(AlgorithmParameterSpec) null, 10, 10);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rw-r--r--, "
                    ~ "maskGenAlgorithm=null, saltLength=10, trailerField=10]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("0", "0", cast(AlgorithmParameterSpec) null, 31, 31);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=0, maskGenAlgorithm=null, saltLength=31, trailerField=31]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("123", "123", cast(AlgorithmParameterSpec) null, 32, 32);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=123, maskGenAlgorithm=null, saltLength=32, trailerField=32]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("-1", "-1", cast(AlgorithmParameterSpec) null, 63, 63);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=-1, maskGenAlgorithm=null, saltLength=63, trailerField=63]");
        }
    }
    {
        auto receiver = new PSSParameterSpec(" ", " ", cast(AlgorithmParameterSpec) null, 64, 64);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm= , maskGenAlgorithm=null, saltLength=64, trailerField=64]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, 100, 100);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\u00E9t\u00E9, "
                    ~ "maskGenAlgorithm=null, saltLength=100, trailerField=100]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("\U0001F600", "\U0001F600",
                cast(AlgorithmParameterSpec) null, (-100), (-100)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("\uFFFD", "\uFFFD", cast(AlgorithmParameterSpec) null, 255, 255);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=\uFFFD, "
                    ~ "maskGenAlgorithm=null, saltLength=255, trailerField=255]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("PSSParameterSpec[", "PSSParameterSpec[",
                cast(AlgorithmParameterSpec) null, 256, 256);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=PSSParameterSpec[, "
                    ~ "maskGenAlgorithm=null, saltLength=256, trailerField=256]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("hashAlgorithm=", "hashAlgorithm=",
                cast(AlgorithmParameterSpec) null, 1000, 1000);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=hashAlgorithm=, "
                    ~ "maskGenAlgorithm=null, saltLength=1000, trailerField=1000]");
        }
    }
    {
        auto receiver = new PSSParameterSpec(", ", ", ", cast(AlgorithmParameterSpec) null, 65_535, 65_535);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, , maskGenAlgorithm=null, "
                    ~ "saltLength=65535, trailerField=65535]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("maskGenAlgorithm=", "maskGenAlgorithm=",
                cast(AlgorithmParameterSpec) null, 65_536, 65_536);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=maskGenAlgorithm=, "
                    ~ "maskGenAlgorithm=null, saltLength=65536, " ~ "trailerField=65536]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("saltLength=", "saltLength=",
                cast(AlgorithmParameterSpec) null, 2_147_483_647, 2_147_483_647);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=saltLength=, "
                    ~ "maskGenAlgorithm=null, saltLength=2147483647, " ~ "trailerField=2147483647]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("trailerField=", "trailerField=",
                cast(AlgorithmParameterSpec) null, int.min, int.min).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("", "", cast(AlgorithmParameterSpec) null, 2_147_483_646, 2_147_483_646);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, maskGenAlgorithm=null, "
                    ~ "saltLength=2147483646, trailerField=2147483646]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("a", "a",
                cast(AlgorithmParameterSpec) null, (-2_147_483_647), (-2_147_483_647)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("abc", "abc", cast(AlgorithmParameterSpec) null, 305_419_896, 305_419_896);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=abc, "
                    ~ "maskGenAlgorithm=null, saltLength=305419896, " ~ "trailerField=305419896]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("ABC", "ABC",
                cast(AlgorithmParameterSpec) null, (-305_419_896), (-305_419_896)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("abc", "\uFFFD",
                cast(AlgorithmParameterSpec) null, 31, (-305_419_896)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("ABC", " ",
                cast(AlgorithmParameterSpec) null, (-2_147_483_647), 32).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("saltLength=", ", ", cast(AlgorithmParameterSpec) null, 10, 2);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=saltLength=, "
                    ~ "maskGenAlgorithm=null, saltLength=10, trailerField=2]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("trailerField=", "hashAlgorithm=",
                cast(AlgorithmParameterSpec) null, (-1), 3).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("rwx", "PSSParameterSpec[", cast(AlgorithmParameterSpec) null, 65_535, 7);
        {
            auto got = receiver.toString();
            assert(
                    got == "PSSParameterSpec[hashAlgorithm=rwx, "
                    ~ "maskGenAlgorithm=null, saltLength=65535, trailerField=7]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("a", "a-b", cast(AlgorithmParameterSpec) null, 3, 2);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, saltLength=3, trailerField=2]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("\uFFFD", "PSSParameterSpec[",
                cast(AlgorithmParameterSpec) null, 256, (-1)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec(", ", "rw-r--r--", cast(AlgorithmParameterSpec) null, 305_419_896, 3);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, , maskGenAlgorithm=null, "
                    ~ "saltLength=305419896, trailerField=3]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("trailerField=", ", ",
                cast(AlgorithmParameterSpec) null, 2_147_483_647, 65_535);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=trailerField=, "
                    ~ "maskGenAlgorithm=null, saltLength=2147483647, " ~ "trailerField=65535]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("ABC", "a", cast(AlgorithmParameterSpec) null, 2_147_483_647, 3);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=ABC, "
                    ~ "maskGenAlgorithm=null, saltLength=2147483647, " ~ "trailerField=3]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("a", "\U0001F600", cast(AlgorithmParameterSpec) null, 305_419_896, 100);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=a, maskGenAlgorithm=null, "
                    ~ "saltLength=305419896, trailerField=100]");
        }
    }
    {
        auto receiver = new PSSParameterSpec(", ", "saltLength=", cast(AlgorithmParameterSpec) null, 0, 3);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, , maskGenAlgorithm=null, saltLength=0, trailerField=3]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("trailerField=", ", ", cast(AlgorithmParameterSpec) null, 65_536, 0);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=trailerField=, "
                    ~ "maskGenAlgorithm=null, saltLength=65536, trailerField=0]");
        }
    }
    {
        auto receiver = new PSSParameterSpec(", ", "saltLength=", cast(AlgorithmParameterSpec) null, 2_147_483_646, 7);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, , maskGenAlgorithm=null, "
                    ~ "saltLength=2147483646, trailerField=7]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("trailerField=", ", ", cast(AlgorithmParameterSpec) null, 256, 7);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=trailerField=, "
                    ~ "maskGenAlgorithm=null, saltLength=256, trailerField=7]");
        }
    }
    {
        auto receiver = new PSSParameterSpec(" ", "\u00E9t\u00E9", cast(AlgorithmParameterSpec) null, 65_535, 256);
        {
            auto got = receiver.toString();
            assert(
                    got == "PSSParameterSpec[hashAlgorithm= , maskGenAlgorithm=null, "
                    ~ "saltLength=65535, trailerField=256]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("rw-r--r--", "rwx", cast(AlgorithmParameterSpec) null, 2_147_483_647, 7);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=rw-r--r--, "
                    ~ "maskGenAlgorithm=null, saltLength=2147483647, " ~ "trailerField=7]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("saltLength=", "\u00E9t\u00E9",
                cast(AlgorithmParameterSpec) null, (-305_419_896), 1).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("hashAlgorithm=", "-1",
                cast(AlgorithmParameterSpec) null, 63, int.min).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(new PSSParameterSpec("rw-r--r--", "",
                cast(AlgorithmParameterSpec) null, 64, (-2_147_483_647)).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("123", "0", cast(AlgorithmParameterSpec) null, 2, 1);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=123, maskGenAlgorithm=null, saltLength=2, trailerField=1]");
        }
    }
    {
        auto receiver = new PSSParameterSpec("", " ", cast(AlgorithmParameterSpec) null, 2_147_483_647, 2);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=, maskGenAlgorithm=null, "
                    ~ "saltLength=2147483647, trailerField=2]");
        }
    }
    {
        auto thrown = collectException(new PSSParameterSpec("123", "saltLength=",
                cast(AlgorithmParameterSpec) null, (-100), int.min).toString());
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto receiver = new PSSParameterSpec("hashAlgorithm=", "hashAlgorithm=",
                cast(AlgorithmParameterSpec) null, 64, 32);
        {
            auto got = receiver.toString();
            assert(got == "PSSParameterSpec[hashAlgorithm=hashAlgorithm=, "
                    ~ "maskGenAlgorithm=null, saltLength=64, trailerField=32]");
        }
    }
}
// port:end
