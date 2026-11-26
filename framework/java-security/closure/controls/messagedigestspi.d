// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module digest_spi_control;

@safe:

private final class DigestSpiProbe
{
    private byte last;

    protected void engineUpdate(byte input)
    {
        last = input;
    }

    protected void engineUpdate(scope const(byte)[] input, int offset, int length)
    {
        if (length > 0)
            last = input[offset];
    }

    protected byte[] engineDigest()
    {
        return [last];
    }

    protected void engineReset()
    {
        last = 0;
    }

    int publish(byte input, scope byte[] output)
    {
        engineUpdate(input);
        const digest = engineDigest();
        output[0 .. digest.length] = digest[];
        return cast(int) digest.length;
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
