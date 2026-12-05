/*
 * Copyright (c) 1996, 2023, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/util/zip/
// CRC32.java
// Modified by the Flint authors.

/// The Java type `java.util.zip.CRC32`.
module flint.java.util.zip.crc32;

import flint.java.util.zip.checksum : Checksum;
import flint.java.lang.object : Object_;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.util.zip.CRC32 sha256:0f74f25f928e62aeed152e63f6b1ff18e2928d782ee9a37427046c5f25192b53
/// A class that can be used to compute the CRC-32 of a data stream. Passing a `null` argument to a method in this class
/// will cause a `NullPointerException` to be thrown.
class CRC32 : Object_, Checksum
{
    mixin Checksum.Defaults;

    private int crc;

    /// Creates a new CRC32 object.
    this() pure nothrow @nogc
    {
        // port:translated java.util.zip.CRC32#<init>():
    }

    /// Updates the CRC-32 checksum with the specified byte (the low eight bits of the argument b).
    void update(int b)
    {
        import flint.engine.codec.checksums : crc32Update;
        // port:translated java.util.zip.CRC32#update(int): B3 B9 B12
        crc = crc32Update(crc, b);
    }

    /// Updates the CRC-32 checksum with the specified array of bytes.
    void update(byte[] b, int off, int len)
    {
        import flint.java.internal.compiled.preconditions : javaCheckFromIndexSize;
        // port:translated java.util.zip.CRC32#update(byte[],int,int): B3 B9 B12 B18
        javaCheckFromIndexSize!"AIOOBE"(off, len, cast(int) b.length);
        crc = updateBytes(crc, b, off, len);
    }

    /// Resets CRC-32 to initial value.
    void reset()
    {
        // port:translated java.util.zip.CRC32#reset(): B2 B9
        crc = 0;
    }

    /// Returns CRC-32 value.
    long getValue()
    {
        // port:translated java.util.zip.CRC32#getValue(): B1 B2 B3 B14 B17
        return (cast(long) crc) & 4_294_967_295L;
    }

    private static int updateBytes(int crc, byte[] b, int off, int len) pure
    {
        import flint.engine.codec.checksums : crc32UpdateBytes;
        // port:translated java.util.zip.CRC32#updateBytes(int,byte[],int,int): B1 B3 B12
        updateBytesCheck(b, off, len);
        return crc32UpdateBytes(crc, b, off, len);
    }

    private static void updateBytesCheck(byte[] b, int off, int len) pure
    {
        import flint.java.internal.compiled.preconditions : javaCheckIndex;
        // port:translated java.util.zip.CRC32#updateBytesCheck(byte[],int,int): B1 B2 B3 B4 B5 B7 B12 B18
        if (len <= 0)
        {
            return;
        }
        javaCheckIndex!"AIOOBE"(off, cast(int) b.length);
        javaCheckIndex!"AIOOBE"((off + len) - 1, cast(int) b.length);
    }

    private static int updateByteBuffer(int alder, long addr, int off, int len)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.util.zip.CRC32#updateByteBuffer(int,long,int,int)
        throw compilerStub("calls a pending member [facts]: java.util.zip.CRC32#updateByteBuffer0(int,long,int,int)");
    }

    private static void updateByteBufferCheck(long addr) pure
    {
        import flint.java.lang.nullpointerexception : NullPointerException;
        // port:translated java.util.zip.CRC32#updateByteBufferCheck(long): B2 B3 B5 B7 B11
        if (addr == 0L)
        {
            throw new NullPointerException();
        }
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.util.zip.CRC32#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.util.zip.CRC32"; // Java's getClass().getName()
    }

    // port:pending java.util.zip.CRC32#update(ByteBuffer): type java.nio.ByteBuffer is not mapped to a D symbol

    // port:pending java.util.zip.CRC32#update(int,int): a native method

    // port:pending java.util.zip.CRC32#updateByteBuffer0(int,long,int,int): a native method

    // port:pending java.util.zip.CRC32#updateBytes0(int,byte[],int,int): a native method
}
// port:end
