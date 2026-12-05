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
// Adler32.java
// Modified by the Flint authors.

/// The Java type `java.util.zip.Adler32`.
module flint.java.util.zip.adler32;

import flint.java.util.zip.checksum : Checksum;
import flint.java.lang.object : Object_;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.util.zip.Adler32 sha256:be7b8e18644bb876e511b92ea3c0bc8f66ba55b9bbd89e864a20c8e25b1a6bed
/// A class that can be used to compute the Adler-32 checksum of a data stream. An Adler-32 checksum is almost as
/// reliable as a CRC-32 but can be computed much faster. Passing a `null` argument to a method in this class will cause
/// a `NullPointerException` to be thrown.
class Adler32 : Object_, Checksum
{
    mixin Checksum.Defaults;

    private int adler;

    /// Creates a new Adler32 object.
    this() pure nothrow @nogc
    {
        // port:translated java.util.zip.Adler32#<init>(): B2 B9
        adler = 1;
    }

    /// Updates the checksum with the specified byte (the low eight bits of the argument b).
    void update(int b)
    {
        import flint.engine.codec.checksums : adler32Update;
        // port:translated java.util.zip.Adler32#update(int): B3 B9 B12
        adler = adler32Update(adler, b);
    }

    /// Updates the checksum with the specified array of bytes.
    void update(byte[] b, int off, int len)
    {
        import flint.engine.codec.checksums : adler32UpdateBytes;
        import flint.java.internal.compiled.preconditions : javaCheckFromIndexSize;
        // port:translated java.util.zip.Adler32#update(byte[],int,int): B3 B9 B12 B18
        javaCheckFromIndexSize!"AIOOBE"(off, len, cast(int) b.length);
        adler = adler32UpdateBytes(adler, b, off, len);
    }

    /// Resets the checksum to initial value.
    void reset()
    {
        // port:translated java.util.zip.Adler32#reset(): B2 B9
        adler = 1;
    }

    /// Returns the checksum value.
    long getValue()
    {
        // port:translated java.util.zip.Adler32#getValue(): B1 B2 B3 B14 B17
        return (cast(long) adler) & 4_294_967_295L;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.util.zip.Adler32#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.util.zip.Adler32"; // Java's getClass().getName()
    }

    // port:pending java.util.zip.Adler32#update(ByteBuffer): type java.nio.ByteBuffer is not mapped to a D symbol

    // port:pending java.util.zip.Adler32#update(int,int): a native method

    // port:pending java.util.zip.Adler32#updateByteBuffer(int,long,int,int): a native method

    // port:pending java.util.zip.Adler32#updateBytes(int,byte[],int,int): a native method
}
// port:end
