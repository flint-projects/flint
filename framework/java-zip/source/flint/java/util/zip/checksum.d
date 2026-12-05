/*
 * Copyright (c) 1996, 2014, Oracle and/or its affiliates. All rights reserved.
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
// Checksum.java
// Modified by the Flint authors.

/// The Java type `java.util.zip.Checksum`.
module flint.java.util.zip.checksum;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.util.zip.Checksum sha256:df5cd5c006f502bf005bc48fe05f9e81212f05721ad17018fc37845267617c80
/// An interface representing a data checksum.
interface Checksum
{
    /// Updates the current checksum with the specified byte.
    void update(int b);

    /// Updates the current checksum with the specified array of bytes.
    void update(byte[] b);

    /// Updates the current checksum with the specified array of bytes.
    void update(byte[] b, int off, int len);

    /// Returns the current checksum value.
    long getValue();

    /// Resets the checksum to its initial value.
    void reset();

    /// R3: implementors mix the default methods in with `mixin Checksum.Defaults;`.
    mixin template Defaults()
    {
        /// Updates the current checksum with the specified array of bytes.
        void update(byte[] b)
        {
            // port:translated java.util.zip.Checksum#update(byte[]): B2 B3 B12
            this.update(b, 0, cast(int) b.length);
        }
    }

    // port:pending java.util.zip.Checksum#update(ByteBuffer): type java.nio.ByteBuffer is not mapped to a D symbol
}
// port:end
