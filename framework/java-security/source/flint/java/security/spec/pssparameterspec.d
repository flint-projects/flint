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
import flint.java.lang.runtimeexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.spec.PSSParameterSpec sha256:4b40ba327ecd6290502fb00afaeaca8cb7cf20f34d7f9a8a46aa3053e65471ae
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
// port:end
