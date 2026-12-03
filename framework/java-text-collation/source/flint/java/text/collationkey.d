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

/*
 * (C) Copyright Taligent, Inc. 1996 - All Rights Reserved
 * (C) Copyright IBM Corp. 1996 - All Rights Reserved
 *
 *   The original version of this source code and documentation is copyrighted
 * and owned by Taligent, Inc., a wholly-owned subsidiary of IBM. These
 * materials are provided under terms of a License Agreement between Taligent
 * and Sun. This technology is protected by multiple US and International
 * patents. This notice and attribution to Taligent may not be removed.
 *   Taligent is a registered trademark of Taligent, Inc.
 *
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/text/CollationKey.java
// Modified by the Flint authors.

/// The Java type `java.text.CollationKey`.
module flint.java.text.collationkey;

import flint.java.lang.comparable : Comparable;
import flint.java.lang.javaobject : JavaObject;

@safe:

/++
A `String` under the rules of a specific `Collator`: comparing two keys with `compareTo` gives the result of the
collator's `compare` on their source strings, faster when strings are compared many times (sorting). Keys from
different collators are not comparable. `Collator.getCollationKey` creates them.
+/
abstract class CollationKey : Comparable!CollationKey
{
    mixin JavaObject;

    private immutable string source;

    /// Java's `equals`: keys of the same collator class with the same key data are equal.
    abstract bool equals(Object target);

    /// Java's `hashCode`.
    abstract int hashCode();

    /// Compares this key with `target`: negative, zero or positive as this key orders before, with or after it.
    abstract int compareTo(CollationKey target);

    /// The string this key represents.
    string getSourceString() const pure nothrow @nogc
    {
        return source;
    }

    /// The key as bytes that compare (unsigned, lexicographically) as the keys do.
    abstract byte[] toByteArray() const;

    /// A key for `source`. A null string is the empty one (R26).
    protected this(string source) pure nothrow @nogc
    {
        this.source = source;
    }
}
