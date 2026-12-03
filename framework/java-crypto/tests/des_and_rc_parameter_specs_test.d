// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// DESKeySpec, DESedeKeySpec, RC2ParameterSpec and RC5ParameterSpec take byte[] arguments, which the porter's
/// oracle cannot sample; these cases were recorded on Temurin 21.0.13.
module des_and_rc_parameter_specs_test;

import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.negativearraysizeexception : NegativeArraySizeException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.javax.crypto.spec.deskeyspec : DESKeySpec;
import flint.javax.crypto.spec.desedekeyspec : DESedeKeySpec;
import flint.javax.crypto.spec.rc2parameterspec : RC2ParameterSpec;
import flint.javax.crypto.spec.rc5parameterspec : RC5ParameterSpec;
import std.exception : collectException;

@safe:

private bool threw(E)(Exception e, string message)
{
    return e !is null && typeid(e) is typeid(E) && e.msg == message;
}

private byte[] tenBytes()
{
    return [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
}

@("DESKeySpec copies eight bytes from the offset and checks the size with Java's int arithmetic")
unittest
{
    assert(new DESKeySpec(tenBytes(), 2).getKey() == [3, 4, 5, 6, 7, 8, 9, 10]);
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(tenBytes(), 3)), "Wrong key size"));
    assert(threw!InvalidKeyException(collectException(new DESKeySpec(tenBytes(), int.min)), "Wrong key size"));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new DESKeySpec(tenBytes(), -1)),
            "arraycopy: source index -1 out of bounds for byte[10]"));
    assert(collectException!NullPointerException(new DESKeySpec(null, 0)) !is null);
}

@("DESKeySpec recognises weak keys and parity-adjusted keys")
unittest
{
    byte[] weak = [
        0x1F, cast(byte) 0xE0, 0x1F, cast(byte) 0xE0, 0x0E, cast(byte) 0xF1, 0x0E, cast(byte) 0xF1
    ];
    byte[] parity = [1, 2, 4, 7, 8, 11, 13, 14];
    assert(DESKeySpec.isWeak(weak, 0));
    assert(!DESKeySpec.isWeak(tenBytes(), 0));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(DESKeySpec.isWeak(tenBytes(),
            -1)), "Index -1 out of bounds for length 10"));
    assert(threw!InvalidKeyException(collectException(DESKeySpec.isWeak(null, 0)), "null key"));
    assert(DESKeySpec.isParityAdjusted(parity, 0));
    assert(!DESKeySpec.isParityAdjusted(tenBytes(), 0));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(DESKeySpec.isParityAdjusted(tenBytes(),
            -2)), "Index -2 out of bounds for length 10"));
}

@("DESedeKeySpec copies 24 bytes and checks each DES key's parity")
unittest
{
    auto key = new byte[26];
    foreach (i, ref b; key)
        b = cast(byte)(i * 3 + 1);
    auto expected = new byte[24];
    foreach (i, ref b; expected)
        b = cast(byte)((i + 2) * 3 + 1);
    assert(new DESedeKeySpec(key, 2).getKey() == expected);
    assert(threw!InvalidKeyException(collectException(new DESedeKeySpec(key, 3)), "Wrong key size"));
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new DESedeKeySpec(key, -1)),
            "arraycopy: source index -1 out of bounds for byte[26]"));
    const byte[] parity = [1, 2, 4, 7, 8, 11, 13, 14];
    auto parity24 = (parity ~ parity ~ parity).dup;
    assert(DESedeKeySpec.isParityAdjusted(parity24, 0));
    assert(!DESedeKeySpec.isParityAdjusted(key, 0));
    assert(collectException!NullPointerException(DESedeKeySpec.isParityAdjusted(null, 0)) !is null);
}

@("RC2ParameterSpec and RC5ParameterSpec copy their IVs and compare them as Arrays.equals does")
unittest
{
    assert(threw!ArrayIndexOutOfBoundsException(collectException(new RC2ParameterSpec(40,
            tenBytes(), -1)), "arraycopy: source index -1 out of bounds for byte[10]"));
    auto rc2 = new RC2ParameterSpec(40, tenBytes(), 2);
    assert(rc2.getIV() == [3, 4, 5, 6, 7, 8, 9, 10]);
    assert(rc2.equals(new RC2ParameterSpec(40, tenBytes(), 2)));
    assert(!new RC2ParameterSpec(40).equals(rc2));
    assert(rc2.hashCode() == 264);
    assert(new RC5ParameterSpec(1, 12, 32, tenBytes(), 0).getIV() == [1, 2, 3, 4, 5, 6, 7, 8]);
    assert(collectException!NegativeArraySizeException(new RC5ParameterSpec(1, 12, -16, tenBytes(), 0)) !is null);
    assert(!new RC5ParameterSpec(1, 12, 32, tenBytes(), 0).equals(new RC5ParameterSpec(1, 12, 32, tenBytes(), 1)));
}
