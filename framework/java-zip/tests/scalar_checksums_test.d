// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module scalar_checksums_test;

import flint.java.util.zip.adler32 : Adler32;
import flint.java.util.zip.checksum : Checksum;
import flint.java.util.zip.crc32 : CRC32;

@safe:

@("Adler32 follows pinned Java scalar checksum vectors")
unittest
{
    checkScalarVectors(new Adler32(), 1, 0x091e01deL, 0x01000100L, 0xadf67f81L);
}

@("Byte-array updates match the scalar path, including split and empty slices")
unittest
{
    auto crc32 = new CRC32();
    auto adler32 = new Adler32();
    auto input = (cast(const(byte)[]) "flint checksum array updates").dup; // Java's byte[]: mutable

    foreach (checksum; [cast(Checksum) crc32, cast(Checksum) adler32])
    {
        const initial = checksum.getValue();

        checksum.reset();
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

        checksum.reset();
        checksum.update(input[0 .. 0]);
        checksum.update(null);
        assert(checksum.getValue() == initial);

        checksum.reset();
        checksum.update(input);
        checksum.update(null);
        checksum.update(input[0 .. 0]);
        assert(checksum.getValue() == whole);
    }
}

private void checkScalarVectors(Checksum checksum, long initial, long known, long signed, long allBytes)
{
    assert(checksum.getValue() == initial);
    foreach (ubyte value; cast(const(ubyte)[]) "123456789")
        checksum.update(value);
    assert(checksum.getValue() == known);
    checksum.reset();
    assert(checksum.getValue() == initial);
    checksum.update(-1);
    assert(checksum.getValue() == signed);
    checksum.reset();
    foreach (value; 0 .. 256)
        checksum.update(0x5a0000 | value);
    assert(checksum.getValue() == allBytes);
    checksum.reset();
    assert(checksum.getValue() == initial);
}
