/++
The checksum natives of `java.util.zip` for the compiled JDK (ADR-038 engines; engine bindings
`java.util.zip.CRC32#update(int,int)`, `#updateBytes0(int,byte[],int,int)`,
`java.util.zip.Adler32#update(int,int)`, `#updateBytes(int,byte[],int,int)` and
`java.util.zip.CRC32C#updateBytes(int,byte[],int,int)`).

- **CRC-32 and Adler-32** are zlib's `crc32` and `adler32` over the pinned zlib (`FlintNativeZlib`), as the JDK's
  `CRC32.c` and `Adler32.c` call them, so no new algorithm. A build without the native zlib (a plain `dub test`, the
  compile-library oracle's runners) uses the same functions spelled in D: the reflected CRC-32 table
  (polynomial 0xEDB88320) and Adler-32's two sums modulo 65521. They give zlib's results to the bit, which the tests
  check against zlib whenever it is linked.
- **CRC-32C** is Java's own table algorithm (`CRC32C.updateBytes`): the reflected Castagnoli table (polynomial
  0x82F63B78), built at compile time, one byte at a time on the running register. The JDK's slicing-by-8 and its
  intrinsics compute the same value.

The accumulators are Java's: CRC-32 and Adler-32 take and return the conditioned value Java keeps (`crc32(crc, ...)`
inverts internally), CRC-32C the raw register (`CRC32C` starts it at 0xFFFFFFFF and inverts in `getValue`).

**Ranges.** The JDK's natives read `b[off .. off + len]` without a check: Java checks the range before the native
(`Objects.checkFromIndexSize` in `update(byte[], int, int)`, which compiled code throws as Java's
`ArrayIndexOutOfBoundsException`). These engines keep that contract; a range outside the array is a contract
violation, which D's bounds check reports as a `RangeError` rather than reading out of bounds. So the binding rows
list no `throws`, and every function is `pure nothrow @nogc` and allocates nothing.
+/
module flint.engine.codec.checksums;

import flint.engine.codec.ffi.checksums : zlibChecksums;

@safe:

/// `CRC32.update(int crc, int b)`: the CRC-32 of the low byte of `b` after `crc`.
int crc32Update(int crc, int b) pure nothrow @nogc
{
    const ubyte[1] one = [cast(ubyte) b];
    return cast(int) crc32(cast(uint) crc, one[]);
}

/// `CRC32.updateBytes0(int crc, byte[] b, int off, int len)`.
int crc32UpdateBytes(int crc, scope const(byte)[] b, int off, int len) pure nothrow @nogc
{
    return cast(int) crc32(cast(uint) crc, cast(const(ubyte)[]) b[off .. off + len]);
}

/// `Adler32.update(int adler, int b)`.
int adler32Update(int adler, int b) pure nothrow @nogc
{
    const ubyte[1] one = [cast(ubyte) b];
    return cast(int) adler32(cast(uint) adler, one[]);
}

/// `Adler32.updateBytes(int adler, byte[] b, int off, int len)`.
int adler32UpdateBytes(int adler, scope const(byte)[] b, int off, int len) pure nothrow @nogc
{
    return cast(int) adler32(cast(uint) adler, cast(const(ubyte)[]) b[off .. off + len]);
}

/// `CRC32C.updateBytes(int crc, byte[] b, int off, int end)`: the raw register after `b[off .. end]` (Java passes
/// the end index here, not a length).
int crc32cUpdateBytes(int crc, scope const(byte)[] b, int off, int end) pure nothrow @nogc
{
    uint register = cast(uint) crc;
    foreach (value; cast(const(ubyte)[]) b[off .. end])
        register = (register >> 8) ^ crc32cTable[(register ^ value) & 0xFF];
    return cast(int) register;
}

// zlib's crc32 when it is linked, else the same function in D.
private uint crc32(uint crc, scope const(ubyte)[] data) pure nothrow @nogc
{
    static if (zlibChecksums)
    {
        import flint.engine.codec.ffi.checksums : zlibCrc32;

        if (!__ctfe)
            return zlibCrc32(crc, data);
    }
    return portableCrc32(crc, data);
}

// zlib's adler32 when it is linked, else the same function in D.
private uint adler32(uint adler, scope const(ubyte)[] data) pure nothrow @nogc
{
    static if (zlibChecksums)
    {
        import flint.engine.codec.ffi.checksums : zlibAdler32;

        if (!__ctfe)
            return zlibAdler32(adler, data);
    }
    return portableAdler32(adler, data);
}

// zlib's crc32 spelled in D: the reflected table, the register inverted before and after.
private uint portableCrc32(uint crc, scope const(ubyte)[] data) pure nothrow @nogc
{
    uint register = ~crc;
    foreach (value; data)
        register = (register >> 8) ^ crc32Table[(register ^ value) & 0xFF];
    return ~register;
}

// zlib's adler32 spelled in D: two sums modulo 65521, reduced after runs of 5552 bytes (the longest run whose sums
// can't overflow 32 bits), as zlib reduces them.
private uint portableAdler32(uint adler, scope const(ubyte)[] data) pure nothrow @nogc
{
    enum uint modulus = 65_521, run = 5552;
    uint a = adler & 0xFFFF, s = adler >> 16;
    while (data.length)
    {
        const n = data.length < run ? data.length : run;
        foreach (value; data[0 .. n])
        {
            a += value;
            s += a;
        }
        a %= modulus;
        s %= modulus;
        data = data[n .. $];
    }
    return (s << 16) | a;
}

private immutable uint[256] crc32Table = reflectedTable(0xEDB8_8320);
private immutable uint[256] crc32cTable = reflectedTable(0x82F6_3B78);

// The byte-at-a-time table of a reflected CRC-32 polynomial.
private uint[256] reflectedTable(uint polynomial) pure nothrow @nogc
{
    uint[256] table;
    foreach (n; 0 .. 256)
    {
        uint c = n;
        foreach (_; 0 .. 8)
            c = (c & 1) ? (c >> 1) ^ polynomial : c >> 1;
        table[n] = c;
    }
    return table;
}

unittest
{
    // Temurin 21's java.util.zip.CRC32, Adler32 and CRC32C (getValue: CRC32C's register inverted) over the empty, one-byte
    // and "123456789" inputs, chunked, and through update(int, int), which keeps the low eight bits.
    static immutable byte[] check = cast(immutable(byte)[]) "123456789";
    assert(crc32UpdateBytes(0, check, 3, 0) == 0 && adler32UpdateBytes(1, check, 3, 0) == 1);
    assert(~crc32cUpdateBytes(-1, check, 4, 4) == 0);
    assert(crc32Update(0, 'a') == cast(int) 0xE8B7_BE43 && crc32Update(0, 0x161) == cast(int) 0xE8B7_BE43);
    assert(adler32Update(1, 'a') == 0x0062_0062);
    static immutable byte[] a = ['a'];
    assert(~crc32cUpdateBytes(-1, a, 0, 1) == cast(int) 0xC1D0_4330);
    assert(crc32UpdateBytes(0, check, 0, 9) == cast(int) 0xCBF4_3926);
    assert(adler32UpdateBytes(1, check, 0, 9) == 0x091E_01DE);
    assert(~crc32cUpdateBytes(-1, check, 0, 9) == cast(int) 0xE306_9283);
    int c = 0, d = 1, k = -1;
    foreach (i; 0 .. 9)
    {
        c = (i % 2) ? crc32Update(c, check[i]) : crc32UpdateBytes(c, check, i, 1);
        d = (i % 2) ? adler32Update(d, check[i]) : adler32UpdateBytes(d, check, i, 1);
        k = crc32cUpdateBytes(k, check, i, i + 1);
    }
    assert(c == cast(int) 0xCBF4_3926 && d == 0x091E_01DE && ~k == cast(int) 0xE306_9283);
}

unittest
{
    // A 1 MiB input (byte i = i * 31 mod 251), past zlib's and the D sums' reduction runs: Temurin's values, whole,
    // in three chunks, and over sub-ranges.
    auto big = new byte[1 << 20];
    foreach (i, ref v; big)
        v = cast(byte)(i * 31 % 251);
    const n = cast(int) big.length;
    assert(cast(uint) crc32UpdateBytes(0, big, 0, n) == 0x8744_4ED4);
    assert(cast(uint) adler32UpdateBytes(1, big, 0, n) == 0x06C0_74C6);
    assert(cast(uint)~crc32cUpdateBytes(-1, big, 0, n) == 0xD047_105B);
    int c = crc32UpdateBytes(0, big, 0, 100_000);
    c = crc32UpdateBytes(c, big, 100_000, 900_000);
    c = crc32UpdateBytes(c, big, 1_000_000, n - 1_000_000);
    assert(cast(uint) c == 0x8744_4ED4);
    assert(cast(uint)~crc32cUpdateBytes(-1, big, 7, 5007) == 0x23EC_DE07);
    assert(cast(uint) adler32UpdateBytes(1, big, 123, 77_777) == 0xC6DD_6126);
}

unittest
{
    // The D spellings agree with zlib when it is linked, at the splits around Adler-32's reduction run.
    static if (zlibChecksums)
    {
        import flint.engine.codec.ffi.checksums : zlibAdler32, zlibCrc32;

        ubyte[12_000] data;
        foreach (i, ref v; data)
            v = cast(ubyte)(i * 131 + 7);
        foreach (cut; [0, 1, 5551, 5552, 5553, 11_104, 12_000])
        {
            assert(zlibCrc32(0, data[0 .. cut]) == portableCrc32(0, data[0 .. cut]));
            assert(zlibAdler32(1, data[0 .. cut]) == portableAdler32(1, data[0 .. cut]));
        }
    }
}
