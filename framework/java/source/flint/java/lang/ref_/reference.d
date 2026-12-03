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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ref/Reference.java
// Modified by the Flint authors: the referent is held through flint.engine.aot.weak (gc.weak); no reference handler thread, pending list, clone or FinalReference.
module flint.java.lang.ref_.reference;

import flint.engine.aot.weak : WeakHandle;
import flint.java.lang.ref_.referencequeue : ReferenceQueue;

@safe:

/++
Java's `Reference`: the abstract base of `WeakReference`, `SoftReference` and `PhantomReference` (sealed in Java:
its constructor is package-private here). The referent is held through the `gc.weak` engine
(`flint.engine.aot.weak`): the collector clears it when nothing else holds the referent, and queues this reference
on its `ReferenceQueue`, if it was given one, during the same collection.

Generic as `Reference!T` (R27); the referent is a class or interface reference. `get` waits out a collection in
progress, so a destructor must not call it.
+/
abstract class Reference(T)
{
    private WeakHandle handle_;

    package(flint.java.lang.ref_) this(T referent, ReferenceQueue!T queue)
    {
        import core.exception : onOutOfMemoryError;

        auto target = cast(Object) referent;
        handle_ = queue is null ? WeakHandle.create(target, this) : WeakHandle.create(target, this, queue.handle_);
        if (handle_.isNull)
            onOutOfMemoryError();
    }

    /// The referent, or `null` once this reference was cleared by the program or the collector.
    T get() nothrow @nogc
    {
        return cast(T) handle_.get();
    }

    /// Whether the referent is `obj`; with `null`, whether this reference was cleared. Never makes the referent
    /// reachable, also for a `PhantomReference`.
    final bool refersTo(T obj) nothrow @nogc
    {
        return handle_.refersTo(cast(Object) obj);
    }

    /// Clear the referent, without queueing this reference.
    void clear() nothrow @nogc
    {
        handle_.clear();
    }

    /// Whether this reference is on its queue: queued by the program or the collector, and not yet removed.
    /// Deprecated in Java.
    bool isEnqueued() nothrow @nogc
    {
        return handle_.isEnqueued();
    }

    /// Clear the referent and add this reference to its queue. False when it has no queue or was queued before.
    bool enqueue() nothrow @nogc
    {
        return handle_.enqueue();
    }

    /// Keep `ref_` (R19) reachable up to this call, whatever the optimizer does with the caller's last use.
    pragma(inline, false) static void reachabilityFence(Object ref_) nothrow @nogc
    {
    }

    /// The collector finalized this reference: drop its hold on the bookkeeping.
    ~this() nothrow @nogc
    {
        handle_.release();
    }
}
