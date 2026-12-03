/*
 * Copyright (c) 1997, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/MessageDigestSpi.java.
module flint.java.security.messagedigestspi;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.security.digestexception : DigestException;

@safe:

/// Service-provider methods for MessageDigest.
abstract class MessageDigestSpi
{
    protected int engineGetDigestLength()
    {
        return 0;
    }

    protected abstract void engineUpdate(byte input);

    protected abstract void engineUpdate(scope const(byte)[] input, int offset, int length);

    protected abstract byte[] engineDigest();

    protected int engineDigest(scope byte[] output, int offset, int length)
    {
        auto result = engineDigest();
        if (length < 0 || cast(size_t) length < result.length)
            throw new DigestException("partial digests not returned");
        if (offset < 0)
            throw new IndexOutOfBoundsException("Negative digest output offset");
        const start = cast(size_t) offset;
        if (start > output.length || result.length > output.length - start)
            throw new DigestException("insufficient space in the output buffer to store the digest");
        output[start .. start + result.length] = result;
        return cast(int) result.length;
    }

    protected abstract void engineReset();
}
