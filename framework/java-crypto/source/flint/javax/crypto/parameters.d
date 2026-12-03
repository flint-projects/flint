// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
Composition-root registration of SunJCE's cipher parameters (D-JDK-19).

SunJCE's AES, GCM and ChaCha20-Poly1305 `AlgorithmParameters` are opt-in, as locale data is (D-JDK-12): about
20 KB of DER, hex dump and parameter code that a program using `Cipher` only with parameter specs never needs. An
application that uses them calls `registerCipherParameters()` from its composition root. From then on
`AlgorithmParameters.getInstance("AES")`, `("GCM")` and `("ChaCha20-Poly1305")` give SunJCE's implementations,
`Cipher.getParameters()` returns them and `Cipher.init(..., AlgorithmParameters, ...)` reads them. Before, those
`getInstance` calls throw `NoSuchAlgorithmException` and `getParameters()` returns null.
+/
module flint.javax.crypto.parameters;

@safe:

/// Register SunJCE's AES, GCM and ChaCha20-Poly1305 `AlgorithmParameters` implementations. Idempotent.
void registerCipherParameters() nothrow
{
    import flint.javax.crypto.internal.parameters : ensureRegistered;

    ensureRegistered();
}

@("registerCipherParameters: AlgorithmParameters finds SunJCE's cipher parameters")
unittest
{
    import flint.java.security.algorithmparameters : AlgorithmParameters;

    registerCipherParameters();
    assert(AlgorithmParameters.getInstance("GCM").getProvider().getName() == "SunJCE");
}
