// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;
import flint.java.util.zip.adler32 : Adler32;
import flint.java.util.zip.checksum : Checksum;
import flint.java.util.zip.crc32 : CRC32;

@safe:

int main(string[] args) @system
{
    const input = args.length > 1 ? args[1] : "123456789";
    Checksum crc = new CRC32();
    Checksum adler = new Adler32();
    foreach (ubyte value; cast(const(ubyte)[]) input)
    {
        crc.update(value);
        adler.update(value);
    }
    printf("%08x %08x\n", cast(uint) crc.getValue(), cast(uint) adler.getValue());
    return 0;
}
