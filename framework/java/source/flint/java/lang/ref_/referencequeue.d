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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ref/ReferenceQueue.java
// Modified by the Flint authors: over flint.engine.aot.weak's lock-free queue; remove polls with Thread.sleep instead of waiting on a lock.
module flint.java.lang.ref_.referencequeue;

import flint.engine.aot.weak : QueueHandle;
import flint.java.lang.ref_.reference : Reference;

@safe:

/++
Java's `ReferenceQueue` (R27: `ReferenceQueue!T`; `Reference<? extends T>` results are `Reference!T`): the
collector, or `Reference.enqueue`, adds cleared references, and `poll` and `remove` take them out, the most recent
first, as Java's queue does.

`remove` waits by sleeping the calling logical thread in steps of 1 to 10 ms between polls (`Thread.sleep`), not on
a monitor, so a reference queued meanwhile is seen within about 10 ms. An interrupt throws `InterruptedException`.
+/
class ReferenceQueue(T)
{
    package(flint.java.lang.ref_) QueueHandle handle_;

    /// An empty queue.
    this()
    {
        import core.exception : onOutOfMemoryError;

        handle_ = QueueHandle.create();
        if (handle_.isNull)
            onOutOfMemoryError();
    }

    /// The next queued reference, or `null` when none is queued, without waiting.
    Reference!T poll()
    {
        synchronized (this)
            return cast(Reference!T) handle_.poll();
    }

    /++
    The next queued reference, waiting at most `timeout` milliseconds (0: without limit); `null` when the time runs
    out. Throws `IllegalArgumentException` "Negative timeout value" for a negative timeout, and
    `InterruptedException` when the thread is interrupted while it waits.
    +/
    Reference!T remove(long timeout)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;
        import flint.java.lang.system : System;
        import flint.java.lang.thread : Thread;

        if (timeout < 0)
            throw new IllegalArgumentException("Negative timeout value");
        auto found = poll();
        if (found !is null)
            return found;
        const start = System.nanoTime();
        long step = 1;
        for (;;)
        {
            long pause = step;
            if (timeout != 0)
            {
                const waited = (System.nanoTime() - start) / 1_000_000;
                if (waited >= timeout)
                    return null;
                if (timeout - waited < pause)
                    pause = timeout - waited;
            }
            Thread.sleep(pause);
            found = poll();
            if (found !is null)
                return found;
            if (step < 10)
                step = step * 2 > 10 ? 10 : step * 2;
        }
    }

    /// The next queued reference, waiting as long as it takes.
    Reference!T remove()
    {
        return remove(0);
    }

    /// The collector finalized this queue: drop it and every reference still pending.
    ~this() nothrow @nogc
    {
        handle_.release();
    }
}
