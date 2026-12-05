// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module crc32c_test;

import flint.java.util.zip.checksum : Checksum;
import flint.java.util.zip.crc32c : CRC32C;

@safe:

// CRC32C stays hand-written here until its static table needs no java.lang/java.nio core (cutover 6): its tests moved
// with it from flint:java-zip.

@("CRC32C follows pinned Java scalar checksum vectors")
unittest
{
    Checksum checksum = new CRC32C();
    assert(checksum.getValue() == 0);
    foreach (ubyte value; cast(const(ubyte)[]) "123456789")
        checksum.update(value);
    assert(checksum.getValue() == 0xe3069283L);
    checksum.reset();
    assert(checksum.getValue() == 0);
    checksum.update(-1);
    assert(checksum.getValue() == 0xff000000L);
    checksum.reset();
    foreach (value; 0 .. 256)
        checksum.update(0x5a0000 | value);
    assert(checksum.getValue() == 0x9c44184bL);
}

@("CRC32C byte-array updates match the scalar path, including split and empty slices")
unittest
{
    Checksum checksum = new CRC32C();
    auto input = (cast(const(byte)[]) "flint checksum array updates").dup; // Java's byte[]: mutable
    checksum.update(input);
    const whole = checksum.getValue();
    checksum.reset();
    foreach (value; input)
        checksum.update(value);
    assert(checksum.getValue() == whole);
    foreach (split; 0 .. input.length + 1)
    {
        checksum.reset();
        checksum.update(input[0 .. split]);
        checksum.update(input[split .. $]);
        assert(checksum.getValue() == whole);
    }
}
