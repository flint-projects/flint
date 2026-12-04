// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The engine's `Mac` implementations: HMAC over the pinned OpenSSL, with the key checks and messages of Temurin's
/// `HmacCore`.
module flint.javax.crypto.internal.macs;

import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.security.ffi.crypto : CryptoStatus, NativeMac;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.key : Key;
import flint.java.security.providerexception : ProviderException;
import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.javax.crypto.macspi : MacSpi;
import flint.javax.crypto.secretkey : SecretKey;

@safe:

/// The `MacSpi` of a `Kind.hmac` table row.
final class EngineMacSpi : MacSpi
{
    private immutable(Algorithm)* entry;
    private NativeMac mac;

    this(immutable(Algorithm)* entry)
    in (entry.kind == Kind.hmac)
    {
        this.entry = entry;
        require(mac.open(entry.nativeName));
    }

    protected override int engineGetMacLength()
    {
        return cast(int) mac.macLength();
    }

    protected override void engineInit(Key key, AlgorithmParameterSpec params)
    {
        if (params !is null)
            throw new InvalidAlgorithmParameterException("HMAC does not use parameters");
        if (cast(SecretKey) key is null)
            throw new InvalidKeyException("Secret key expected");
        auto secret = key.getEncoded();
        if (secret is null)
            throw new InvalidKeyException("Missing key data");
        scope (exit)
            secret[] = 0;
        require(mac.initialize(cast(const(ubyte)[]) secret));
    }

    protected override void engineUpdate(byte input)
    {
        byte[1] one = [input];
        require(mac.update(cast(const(ubyte)[]) one[]));
    }

    protected override void engineUpdate(byte[] input, int offset, int len)
    {
        require(mac.update(cast(const(ubyte)[]) input[offset .. offset + len]));
    }

    protected override byte[] engineDoFinal()
    {
        auto output = new byte[mac.macLength()];
        require(mac.finish(cast(ubyte[]) output));
        return output;
    }

    protected override void engineReset()
    {
        require(mac.reset());
    }

    /// An independent copy with the same key and state (`Mac.clone()`).
    EngineMacSpi copy()
    {
        auto copy = new EngineMacSpi(entry, 0);
        require(mac.copyTo(copy.mac));
        return copy;
    }

    // The clone constructor: the native context comes from copyTo.
    private this(immutable(Algorithm)* entry, int) pure nothrow @nogc
    {
        this.entry = entry;
    }
}

private void require(CryptoStatus status)
{
    if (status == CryptoStatus.ok)
        return;
    if (status == CryptoStatus.invalidKey)
        throw new InvalidKeyException("Invalid HMAC key");
    throw new ProviderException("OpenSSL HMAC operation failed");
}
