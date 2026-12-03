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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ref/PhantomReference.java
// Modified by the Flint authors: a D class template (R27).
module flint.java.lang.ref_.phantomreference;

import flint.java.lang.ref_.reference : Reference;
import flint.java.lang.ref_.referencequeue : ReferenceQueue;

@safe:

/// Java's `PhantomReference` (R27: `PhantomReference!T`): `get` always returns `null`; `refersTo` still answers, and
/// the reference is queued once the collector has finalized the referent.
class PhantomReference(T) : Reference!T
{
    /// A phantom reference to `referent`, queued on `q` once the referent is finalized. With a `null` queue it is
    /// never queued, as in Java.
    this(T referent, ReferenceQueue!T q)
    {
        super(referent, q);
    }

    /// Always `null`: a phantom referent is never handed back.
    override T get() nothrow @nogc
    {
        return null;
    }
}
