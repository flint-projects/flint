/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ref/SoftReference.java
// Modified by the Flint authors: a D class template (R27), cleared as a weak reference is: no clock or memory-pressure policy.
module flint.java.lang.ref_.softreference;

import flint.java.lang.ref_.reference : Reference;
import flint.java.lang.ref_.referencequeue : ReferenceQueue;

@safe:

/++
Java's `SoftReference` (R27: `SoftReference!T`). D's collector has no memory-pressure signal, so a soft reference is
cleared as a weak one is: once the collector finds nothing else holds the referent. Java allows that (soft
references may be cleared at any time, and must be before an `OutOfMemoryError`), but a cache built on them keeps
its entries only while something else holds them.
+/
class SoftReference(T) : Reference!T
{
    /// A soft reference to `referent`, with no queue.
    this(T referent)
    {
        super(referent, null);
    }

    /// A soft reference to `referent`, queued on `q` once cleared by the collector (`q` may be `null`).
    this(T referent, ReferenceQueue!T q)
    {
        super(referent, q);
    }

    /// The referent, or `null` once cleared.
    override T get() nothrow @nogc
    {
        return super.get();
    }
}
