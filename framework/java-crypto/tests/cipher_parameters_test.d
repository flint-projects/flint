// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// Cipher.getParameters and Cipher.init with AlgorithmParameters, as Temurin 21.0.13's SunJCE answers them (recorded
/// with `Cipher.getInstance(t).getParameters()` before and after init, and the init exceptions below), once the
/// composition root registered the cipher parameters (D-JDK-17).
module cipher_parameters_test;

import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.keypairgenerator : KeyPairGenerator;
import flint.java.security.securerandom : SecureRandom;
import flint.javax.crypto.cipher : Cipher;
import flint.javax.crypto.parameters : registerCipherParameters;
import flint.javax.crypto.spec.chacha20parameterspec : ChaCha20ParameterSpec;
import flint.javax.crypto.spec.gcmparameterspec : GCMParameterSpec;
import flint.javax.crypto.spec.ivparameterspec : IvParameterSpec;
import flint.javax.crypto.spec.secretkeyspec : SecretKeySpec;
import std.exception : collectException;

@safe:

version (FlintNativeOpenssl)
{
    @("Cipher.getParameters: SunJCE's parameter types, with a random IV before init")
    unittest
    {
        registerCipherParameters(); // opt-in (D-JDK-17)
        auto key = new SecretKeySpec(new byte[16], "AES");
        foreach (transformation; [
            "AES/CBC/PKCS5Padding", "AES/CTR/NoPadding", "AES/CFB/NoPadding",
            "AES/OFB/NoPadding", "AES/CFB8/NoPadding"
        ])
        {
            auto cipher = Cipher.getInstance(transformation);
            auto before = cipher.getParameters();
            assert(before !is null && before.getAlgorithm() == "AES" && before.getEncoded().length == 18);
            cipher.init(Cipher.ENCRYPT_MODE, key, new SecureRandom());
            auto params = cipher.getParameters();
            assert(params.getProvider().getName() == "SunJCE" && params.getEncoded()[2 .. $] == cipher.getIV());
            assert(params !is cipher.getParameters());
        }
        assert(Cipher.getInstance("AES/ECB/PKCS5Padding").getParameters() is null);
        assert(Cipher.getInstance("AES").getParameters() is null);

        auto gcm = Cipher.getInstance("AES/GCM/NoPadding");
        auto random = gcm.getParameters();
        assert(random.getAlgorithm() == "GCM" && random.getEncoded().length == 19);
        assert(random.toString()[$ - 18 .. $] == "]\ntLen(bits):\n128\n");
        gcm.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(96, new byte[12]));
        auto params = gcm.getParameters();
        assert(params.getEncoded() == cast(byte[])[
            0x30, 17, 4, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 12
        ]);
        auto decrypt = Cipher.getInstance("AES/GCM/NoPadding");
        decrypt.init(Cipher.DECRYPT_MODE, key, params);
        assert(decrypt.getIV() == new byte[12]);

        auto chachaKey = new SecretKeySpec(new byte[32], "ChaCha20");
        auto poly = Cipher.getInstance("ChaCha20-Poly1305");
        assert(poly.getParameters().getEncoded().length == 14);
        poly.init(Cipher.ENCRYPT_MODE, chachaKey);
        assert(poly.getParameters().getAlgorithm() == "ChaCha20-Poly1305" && poly.getParameters()
                .getEncoded()[2 .. $] == poly.getIV());
        auto chacha = Cipher.getInstance("ChaCha20");
        assert(chacha.getParameters() is null);
        chacha.init(Cipher.ENCRYPT_MODE, chachaKey, new ChaCha20ParameterSpec(new byte[12], 1));
        assert(chacha.getParameters() is null);

        auto rsa = Cipher.getInstance("RSA/ECB/PKCS1Padding");
        rsa.init(Cipher.ENCRYPT_MODE, KeyPairGenerator.getInstance("RSA").generateKeyPair().getPublic());
        assert(rsa.getParameters() is null);
    }

    @("Cipher.init with AlgorithmParameters: SunJCE's parameter checks and messages")
    unittest
    {
        // A cause's message names its class as javaToString does (Flint's module path, Java's simple name).
        enum ipse = "flint.java.security.spec.invalidparameterspecexception.InvalidParameterSpecException: ";
        registerCipherParameters(); // opt-in (D-JDK-17)
        auto key = new SecretKeySpec(new byte[16], "AES");
        auto gcm = AlgorithmParameters.getInstance("GCM");
        gcm.init(new GCMParameterSpec(96, new byte[12]));
        auto aes = AlgorithmParameters.getInstance("AES");
        aes.init(new IvParameterSpec(new byte[16]));

        auto cbc = Cipher.getInstance("AES/CBC/PKCS5Padding");
        assert(collectException!InvalidAlgorithmParameterException(cbc.init(Cipher.DECRYPT_MODE,
                key, gcm)).msg == "Wrong parameter type: IV expected");
        cbc.init(Cipher.DECRYPT_MODE, key, aes);
        assert(cbc.getIV() == new byte[16]);
        cbc.init(Cipher.ENCRYPT_MODE, key, cast(AlgorithmParameters) null);
        assert(cbc.getIV().length == 16);
        assert(collectException!InvalidAlgorithmParameterException(Cipher.getInstance("AES/ECB/PKCS5Padding")
                .init(Cipher.ENCRYPT_MODE, key, aes)).msg == "ECB mode cannot use IV");
        assert(collectException!InvalidAlgorithmParameterException(Cipher.getInstance("AES/GCM/NoPadding")
                .init(Cipher.DECRYPT_MODE, key, aes)).msg == ipse ~ "Inappropriate parameter specification");
        auto unset = AlgorithmParameters.getInstance("GCM");
        assert(collectException!InvalidAlgorithmParameterException(Cipher.getInstance("AES/GCM/NoPadding")
                .init(Cipher.DECRYPT_MODE, key, unset)).msg == ipse ~ "not initialized");
        assert(collectException!InvalidAlgorithmParameterException(Cipher.getInstance("AES/CBC/NoPadding")
                .init(Cipher.DECRYPT_MODE,
                key, AlgorithmParameters.getInstance("AES"))).msg == "Wrong parameter type: IV expected");

        auto chachaKey = new SecretKeySpec(new byte[32], "ChaCha20");
        assert(collectException!InvalidAlgorithmParameterException(Cipher.getInstance("ChaCha20")
                .init(Cipher.ENCRYPT_MODE, chachaKey, aes)).msg == "AlgorithmParameters not supported");
        auto poly = Cipher.getInstance("ChaCha20-Poly1305");
        assert(collectException!InvalidAlgorithmParameterException(poly.init(Cipher.DECRYPT_MODE,
                chachaKey, aes)).msg == "Invalid parameter type: AES");
        auto nonce = AlgorithmParameters.getInstance("chacha20-poly1305");
        assert(collectException!InvalidAlgorithmParameterException(poly.init(Cipher.DECRYPT_MODE,
                chachaKey, nonce)).msg == "flint.java.io.IOException: not initialized");
        nonce.init(new IvParameterSpec(new byte[12]));
        poly.init(Cipher.DECRYPT_MODE, chachaKey, nonce);
        assert(poly.getIV() == new byte[12]);
    }
}
