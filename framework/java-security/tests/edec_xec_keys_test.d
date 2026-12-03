// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// EdDSA and XDH keys as EdECPublicKey, EdECPrivateKey, XECPublicKey and XECPrivateKey, and their KeyFactory specs.
/// The expected encodings, components and messages were recorded on Temurin 21.0.13 (SunEC).
module edec_xec_keys_test;

import flint.java.math.biginteger : BigInteger;
import flint.java.security.interfaces.edecprivatekey : EdECPrivateKey;
import flint.java.security.interfaces.edecpublickey : EdECPublicKey;
import flint.java.security.interfaces.xecprivatekey : XECPrivateKey;
import flint.java.security.interfaces.xecpublickey : XECPublicKey;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.keyfactory : KeyFactory;
import flint.java.security.keypairgenerator : KeyPairGenerator;
import flint.java.security.spec.ecgenparameterspec : ECGenParameterSpec;
import flint.java.security.spec.edecpoint : EdECPoint;
import flint.java.security.spec.edecprivatekeyspec : EdECPrivateKeySpec;
import flint.java.security.spec.edecpublickeyspec : EdECPublicKeySpec;
import flint.java.security.spec.invalidkeyspecexception : InvalidKeySpecException;
import flint.java.security.spec.namedparameterspec : NamedParameterSpec;
import flint.java.security.spec.rsapublickeyspec : RSAPublicKeySpec;
import flint.java.security.spec.x509encodedkeyspec : X509EncodedKeySpec;
import flint.java.security.spec.xecprivatekeyspec : XECPrivateKeySpec;
import flint.java.security.spec.xecpublickeyspec : XECPublicKeySpec;
import std.exception : collectException;

@safe:

private string hex(scope const(byte)[] bytes) pure
{
    enum digits = "0123456789abcdef";
    char[] text;
    foreach (b; bytes)
        text ~= [digits[(b >> 4) & 0xf], digits[b & 0xf]];
    return text.idup;
}

private byte[] seed()
{
    auto bytes = new byte[32];
    foreach (i, ref b; bytes)
        b = cast(byte)(i + 1);
    return bytes;
}

private bool threw(E)(Exception e, string message)
{
    return e !is null && typeid(e) is typeid(E) && e.msg == message;
}

private enum ike = "flint.java.security.invalidkeyexception.InvalidKeyException: ";

@("EdDSA keys from EdECPrivateKeySpec and EdECPublicKeySpec, and their components")
unittest
{
    auto ed = KeyFactory.getInstance("EdDSA");
    auto priv = cast(EdECPrivateKey) ed.generatePrivate(
            new EdECPrivateKeySpec(new NamedParameterSpec("ed25519"), seed()));
    assert(priv !is null && (cast(Key) priv).getAlgorithm() == "EdDSA");
    enum edPkcs8 = "302e020100300506032b657004220420"
        ~ "0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20";
    assert(hex((cast(Key) priv).getEncoded()) == edPkcs8);
    assert(priv.getParams().getName() == "Ed25519" && priv.getBytes().get() == seed());

    auto pub = cast(EdECPublicKey) ed.generatePublic(new EdECPublicKeySpec(new NamedParameterSpec("Ed25519"),
            new EdECPoint(true, BigInteger.valueOf(12_345))));
    enum encoded = "302a300506032b65700321003930000000000000000000000000000000000000000000000000000000000080";
    assert(hex((cast(Key) pub).getEncoded()) == encoded);
    assert(pub.getPoint().isXOdd() && pub.getPoint().getY().intValue() == 12_345);
    assert(pub.getParams().getName() == "Ed25519");
    auto again = cast(EdECPublicKey) ed.generatePublic(new X509EncodedKeySpec((cast(Key) pub).getEncoded()));
    assert(again.getPoint().isXOdd() && again.getPoint().getY().intValue() == 12_345);

    auto big = ed.generatePublic(new EdECPublicKeySpec(new NamedParameterSpec("Ed25519"),
            new EdECPoint(false, BigInteger.valueOf(1).shiftLeft(300))));
    assert(hex(big.getEncoded()) == "302a300506032b6570032100" ~ "00".replicate(32));
    auto negative = ed.generatePublic(new EdECPublicKeySpec(new NamedParameterSpec("Ed25519"),
            new EdECPoint(false, BigInteger.valueOf(-5))));
    assert(hex(negative.getEncoded()) == "302a300506032b6570032100fb" ~ "00".replicate(31));
    auto ed448 = ed.generatePublic(new EdECPublicKeySpec(new NamedParameterSpec("Ed448"),
            new EdECPoint(true, BigInteger.valueOf(2))));
    assert(hex(ed448.getEncoded()) == "3043300506032b6571033a0002" ~ "00".replicate(55) ~ "80");
}

@("XDH keys from XECPublicKeySpec and XECPrivateKeySpec: u modulo p, the scalar's copy")
unittest
{
    auto xdh = KeyFactory.getInstance("XDH");
    auto pub = cast(XECPublicKey) xdh.generatePublic(new XECPublicKeySpec(new NamedParameterSpec("X25519"),
            BigInteger.valueOf(9)));
    assert(hex((cast(Key) pub).getEncoded()) == "302a300506032b656e03210009" ~ "00".replicate(31));
    assert(pub.getU().intValue() == 9 && (cast(NamedParameterSpec) pub.getParams()).getName() == "X25519");
    auto wrapped = cast(XECPublicKey) xdh.generatePublic(new XECPublicKeySpec(new NamedParameterSpec("X25519"),
            BigInteger.valueOf(1).shiftLeft(255).add(BigInteger.valueOf(10))));
    assert(wrapped.getU().intValue() == 29);
    auto high = new byte[32];
    high[] = -1;
    auto top = xdh.generatePublic(new XECPublicKeySpec(new NamedParameterSpec("X25519"), new BigInteger(1, high)));
    assert(hex(top.getEncoded()) == "302a300506032b656e03210025" ~ "00".replicate(31));
    assert((cast(XECPublicKey) xdh.generatePublic(new X509EncodedKeySpec(top.getEncoded()))).getU().intValue() == 37);
    // An ECGenParameterSpec is a NamedParameterSpec.
    assert(xdh.generatePublic(new XECPublicKeySpec(new ECGenParameterSpec("x25519"),
            BigInteger.valueOf(2))).getEncoded()[$ - 32] == 2);

    auto x25519 = new NamedParameterSpec("X25519");
    auto priv = cast(XECPrivateKey) xdh.generatePrivate(new XECPrivateKeySpec(x25519, seed()));
    enum xPkcs8 = "302e020100300506032b656e04220420"
        ~ "0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20";
    assert(hex((cast(Key) priv).getEncoded()) == xPkcs8);
    assert(priv.getScalar().get() == seed() && priv.getScalar().get() !is priv.getScalar().get());
    assert(hex(xdh.generatePrivate(new XECPrivateKeySpec(new NamedParameterSpec("X448"),
            new byte[56])).getEncoded()) == "3046020100300506032b656f043a0438" ~ "00".replicate(56));
    assert(hex(xdh.generatePublic(new XECPublicKeySpec(new NamedParameterSpec("X448"),
            BigInteger.valueOf(5))).getEncoded()) == "3042300506032b656f03390005" ~ "00".replicate(55));
}

@("EdDSA and XDH KeyFactory: SunEC's messages for other specs, curves and lengths")
unittest
{
    auto ed = KeyFactory.getInstance("EdDSA");
    auto xdh = KeyFactory.getInstance("XDH");
    auto point = new EdECPoint(true, BigInteger.valueOf(2));
    assert(threw!InvalidKeySpecException(collectException(KeyFactory.getInstance("Ed25519")
            .generatePublic(new EdECPublicKeySpec(new NamedParameterSpec("Ed448"), point))),
            "Parameters must be Ed25519"));
    assert(threw!InvalidKeySpecException(collectException(ed.generatePublic(
            new EdECPublicKeySpec(new NamedParameterSpec("X25519"), point))), "Unsupported name: X25519"));
    assert(threw!InvalidKeySpecException(collectException(ed.generatePrivate(new EdECPrivateKeySpec(
            new NamedParameterSpec("Ed25519"), new byte[31]))), ike ~ "key length is 31, key length must be 32"));
    assert(threw!InvalidKeySpecException(collectException(ed.generatePrivate(new EdECPrivateKeySpec(
            new ECGenParameterSpec("secp256r1"), new byte[32]))), "Unsupported name: secp256r1"));
    auto rsaSpec = new RSAPublicKeySpec(BigInteger.valueOf(1), BigInteger.valueOf(1));
    assert(threw!InvalidKeySpecException(collectException(ed.generatePublic(rsaSpec)),
            "Only X509EncodedKeySpec and EdECPublicKeySpec are supported"));
    assert(threw!InvalidKeySpecException(collectException(ed.generatePublic(null)),
            "Only X509EncodedKeySpec and EdECPublicKeySpec are supported"));
    assert(threw!InvalidKeySpecException(collectException(xdh.generatePublic(rsaSpec)),
            "Only X509EncodedKeySpec and XECPublicKeySpec are supported"));
    assert(threw!InvalidKeySpecException(collectException(xdh.generatePrivate(new XECPrivateKeySpec(
            new NamedParameterSpec("X25519"), new byte[31]))), ike ~ "key length must be 32"));
    assert(threw!InvalidKeySpecException(collectException(KeyFactory.getInstance("X25519")
            .generatePublic(new XECPublicKeySpec(new NamedParameterSpec("X448"), BigInteger.valueOf(2)))),
            "Parameters must be X25519"));
    assert(threw!InvalidKeySpecException(collectException(xdh.generatePublic(new XECPublicKeySpec(
            new NamedParameterSpec("Ed25519"), BigInteger.valueOf(2)))), "Unsupported name: Ed25519"));
}

version (FlintNativeOpenssl)
{
    @("EdDSA and XDH: generated keys implement the interfaces; translateKey across curves")
    unittest
    {
        auto edPair = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
        assert(cast(EdECPublicKey) edPair.getPublic() !is null);
        assert((cast(EdECPrivateKey) edPair.getPrivate()).getBytes().get().length == 32);
        auto xPair = KeyPairGenerator.getInstance("X448").generateKeyPair();
        assert((cast(XECPrivateKey) xPair.getPrivate()).getScalar().get().length == 56);
        assert((cast(XECPublicKey) xPair.getPublic()).getU().bitLength() <= 448);

        // The point and u read from OpenSSL's encodings rebuild the same keys.
        auto ed = KeyFactory.getInstance("EdDSA");
        auto edPub = cast(EdECPublicKey) edPair.getPublic();
        assert(ed.generatePublic(new EdECPublicKeySpec(edPub.getParams(), edPub.getPoint()))
                .getEncoded() == edPair.getPublic().getEncoded());
        auto xPub = cast(XECPublicKey) xPair.getPublic();
        auto xdh = KeyFactory.getInstance("XDH");
        assert(xdh.generatePublic(new XECPublicKeySpec(xPub.getParams(), xPub.getU()))
                .getEncoded() == xPair.getPublic().getEncoded());
        assert(ed.translateKey(edPair.getPublic()).getEncoded() == edPair.getPublic().getEncoded());
        assert(threw!InvalidKeyException(collectException(KeyFactory.getInstance("X25519")
                .translateKey(edPair.getPublic())), "Unsupported OID: 1.3.101.112"));
        assert(threw!InvalidKeyException(collectException(ed.translateKey(xPair.getPublic())),
                "Unsupported OID: 1.3.101.111"));
        assert(threw!InvalidKeyException(collectException(KeyFactory.getInstance("X25519")
                .translateKey(xPair.getPublic())), "Parameters must be X25519"));
    }
}

private string replicate(string text, size_t count) pure
{
    string result;
    foreach (_; 0 .. count)
        result ~= text;
    return result;
}
