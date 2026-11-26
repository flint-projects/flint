// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module digest_spi_probe;

import flint.java.security.messagedigestspi : MessageDigestSpi;

@safe:

private final class DigestSpiProbe : MessageDigestSpi
{
    private byte last;

    override protected void engineUpdate(byte input)
    {
        last = input;
    }

    override protected void engineUpdate(scope const(byte)[] input, int offset, int length)
    {
        if (length > 0)
            last = input[offset];
    }

    override protected byte[] engineDigest()
    {
        return [last];
    }

    override protected void engineReset()
    {
        last = 0;
    }

    int publish(byte input, scope byte[] output)
    {
        engineUpdate(input);
        return super.engineDigest(output, 0, cast(int) output.length);
    }
}

int main(string[] arguments)
{
    if (arguments.length < 2 || arguments[1].length == 0)
        return 1;
    byte[1] result;
    const input = cast(byte) arguments[1][0];
    return new DigestSpiProbe().publish(input, result[]) == 1 && result[0] == input ? 0 : 1;
}
