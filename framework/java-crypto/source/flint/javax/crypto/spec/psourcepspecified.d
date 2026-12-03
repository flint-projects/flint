/*
 * Copyright (c) 2003, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13, src/java.base/share/classes/javax/crypto/spec/PSource.java.
module flint.javax.crypto.spec.psourcepspecified;

import flint.javax.crypto.spec.psource : PSource;

@safe:

/++
`PSource.PSpecified`, hoisted to module level (R13): the explicitly specified value of the encoding input P in OAEP
padding (the OAEP label). The porter keeps `PSource` and emits no alias for its nested classes yet, so Java's
`PSource.PSpecified` is spelled `PSourcePSpecified`.
+/
final class PSourcePSpecified : PSource
{
    private byte[] p;

    /// The encoding input P whose value is the empty byte array: OAEP's default label.
    static PSourcePSpecified DEFAULT() pure
    {
        return new PSourcePSpecified((new byte[1])[0 .. 0]); // a non-null empty array
    }

    /// Constructs the source explicitly specifying `p` as the encoding input; `p` is copied.
    this(byte[] p) pure
    {
        import flint.java.internal.nullcheck : throwNullPointerException;

        super("PSpecified");
        if (p is null)
            throwNullPointerException();
        this.p = p.length == 0 ? p : p.dup;
    }

    /// The value of the encoding input P, a copy.
    byte[] getValue() pure nothrow
    {
        return p.length == 0 ? p : p.dup;
    }
}

@("PSourcePSpecified: copies its value; DEFAULT is the empty label")
unittest
{
    byte[] label = [1, 2];
    auto source = new PSourcePSpecified(label);
    label[0] = 9;
    assert(source.getValue() == [1, 2] && source.getAlgorithm() == "PSpecified");
    assert(PSourcePSpecified.DEFAULT().getValue().length == 0);
}
