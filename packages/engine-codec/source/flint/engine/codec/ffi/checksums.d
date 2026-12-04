/// zlib's CRC-32 and Adler-32 for `flint.engine.codec.checksums`, when the pinned zlib is linked
/// (`FlintNativeZlib`). Private to `flint:engine-codec`.
module flint.engine.codec.ffi.checksums;

import core.stdc.config : c_ulong;

@safe:

version (FlintNativeZlib)
{
    /// Whether these wrappers reach the pinned zlib.
    package(flint.engine.codec) enum bool zlibChecksums = true;

    private extern (C) c_ulong crc32_z(c_ulong crc, const(ubyte)* data, size_t length) @system pure nothrow @nogc;
    private extern (C) c_ulong adler32_z(c_ulong adler, const(ubyte)* data, size_t length) @system pure nothrow @nogc;

    // zlib's crc32_z and adler32_z read only their arguments and zlib's constant tables, so they are declared pure.
    // SAFETY: the scoped slice has `data.length` live bytes; zlib reads them synchronously and keeps no pointer.
    // An empty slice never reaches zlib, whose null-pointer form resets the accumulator.
    package(flint.engine.codec) uint zlibCrc32(uint crc, scope const(ubyte)[] data) @trusted pure nothrow @nogc
    {
        return data.length == 0 ? crc : cast(uint) crc32_z(crc, data.ptr, data.length);
    }

    // SAFETY: as zlibCrc32: `data.length` live bytes, read synchronously, no pointer kept, never an empty call.
    package(flint.engine.codec) uint zlibAdler32(uint adler, scope const(ubyte)[] data) @trusted pure nothrow @nogc
    {
        return data.length == 0 ? adler : cast(uint) adler32_z(adler, data.ptr, data.length);
    }
}
else
{
    /// Whether these wrappers reach the pinned zlib.
    package(flint.engine.codec) enum bool zlibChecksums = false;
}
