// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// PolicyQualifierInfo over the DER and hex dump engines. Its constructor takes a byte[], which the porter's oracle
/// cannot sample beyond a few arrays; these cases were recorded on Temurin 21.0.13 (`new PolicyQualifierInfo(bytes)`,
/// then getPolicyQualifierId, getPolicyQualifier and toString, or the exception's class and message).
module policy_qualifier_info_test;

import flint.java.io.eofexception : EOFException;
import flint.java.io.ioexception : IOException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.cert.policyqualifierinfo : PolicyQualifierInfo;
import std.exception : collectException;

@safe:

private bool threw(E)(Exception e, string message)
{
    return e !is null && typeid(e) is typeid(E) && e.msg == message;
}

@("PolicyQualifierInfo: a CPS pointer qualifier, its OID, bytes and hex dump")
unittest
{
    byte[] cps = [
        0x30, 0x19, 0x06, 0x08, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x02, 0x01, 0x16, 0x0d, 'h',
        't', 't', 'p', ':', '/', '/', 'x', '.', 'o', 'r', 'g', '/'
    ];
    auto info = new PolicyQualifierInfo(cps);
    cps[0] = 0; // the constructor copied the encoding
    assert(info.getPolicyQualifierId() == "1.3.6.1.5.5.7.2.1");
    assert(info.getPolicyQualifier() == [
        22, 13, 104, 116, 116, 112, 58, 47, 47, 120, 46, 111, 114, 103, 47
    ]);
    assert(info.getEncoded()[0] == 0x30);
    assert(info.toString() == "PolicyQualifierInfo: [\n  qualifierID: 1.3.6.1.5.5.7.2.1\n  qualifier: "
            ~ "0000: 16 0D 68 74 74 70 3A 2F   2F 78 2E 6F 72 67 2F     ..http://x.org/\n\n]");
    assert(info.toString() is info.toString());

    auto bare = new PolicyQualifierInfo([
        0x30, 0x0a, 0x06, 0x08, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x02, 0x02
    ]);
    assert(bare.getPolicyQualifierId() == "1.3.6.1.5.5.7.2.2" && bare.getPolicyQualifier().length == 0);
    assert(bare.toString() == "PolicyQualifierInfo: [\n  qualifierID: 1.3.6.1.5.5.7.2.2\n  qualifier: \n]");
    // BER: a long-form length and an indefinite length.
    assert(new PolicyQualifierInfo([0x30, cast(byte) 0x81, 0x03, 0x06, 0x01, 0x2a]).getPolicyQualifierId() == "1.2");
    assert(new PolicyQualifierInfo([0x30, cast(byte) 0x80, 0x06, 0x01, 0x2a, 0, 0]).getPolicyQualifierId() == "1.2");
}

@("PolicyQualifierInfo: Java's exceptions for malformed encodings")
unittest
{
    static Exception thrown(byte[] encoded)
    {
        return collectException(new PolicyQualifierInfo(encoded));
    }

    assert(threw!IOException(thrown([0x31, 0x03, 0x06, 0x01, 0x2a]), "Invalid encoding for PolicyQualifierInfo"));
    assert(threw!IOException(thrown([0x30, 0x03, 0x04, 0x01, 0x2a]), "DerValue.getOID, not an OID 4"));
    assert(threw!IOException(thrown([0x30, 0x02, 0x06, 0x00]),
            "ObjectIdentifier() -- Invalid DER encoding, not ended"));
    assert(threw!IOException(thrown([0x30, 0x03, 0x06, 0x01, 0x2a, 0x00]), "extra data at the end"));
    assert(threw!EOFException(thrown([0x30, 0x05, 0x06, 0x01, 0x2a]), "not enough content"));
    // An empty Java array is a non-null empty slice; a null slice is Java's null (R8).
    auto empty = (new byte[1])[0 .. 0];
    assert(threw!IOException(collectException(new PolicyQualifierInfo(empty)), "Too short"));
    static immutable byte[][] short_ = [[0x30], [0x30, 0x00], [0x30, 0x01, 0x1f]];
    foreach (bytes; short_)
        assert(threw!IOException(collectException(new PolicyQualifierInfo(bytes.dup)), "Too short"));
    assert(collectException!NullPointerException(new PolicyQualifierInfo(null)) !is null);
}
