/*
 * Copyright (c) 2000, 2021, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/SelectionKey.java
// Modified by the Flint authors: a java-nio-channels-spi leaf (SelectionKey, Selector and SelectableChannel refer to
// one another and to java.nio.channels.spi); the attachment is a flint.conc.slot.ProcessSlot instead of a VarHandle.
module flint.java.nio.channels.selectionkey;

import flint.conc.slot : ProcessSlot;
import flint.java.nio.channels.selectablechannel : SelectableChannel;
import flint.java.nio.channels.selector : Selector;

@safe:

/++
Java's `SelectionKey`: the registration of a `SelectableChannel` with a `Selector`, its interest set and its ready
set. Leaf of `flint:java-nio-channels-spi`: import `flint.java.nio.channels.selectionkey`.

`interestOpsOr` and `interestOpsAnd` lock the key with D's monitor (Java's `synchronized (this)`).
+/
abstract class SelectionKey
{
    /// Read readiness.
    enum int OP_READ = 1 << 0;
    /// Write readiness.
    enum int OP_WRITE = 1 << 2;
    /// Connect completion.
    enum int OP_CONNECT = 1 << 3;
    /// Accept readiness.
    enum int OP_ACCEPT = 1 << 4;

    private shared ProcessSlot!Object attachment_;

    /// For subclasses.
    protected this() pure nothrow @nogc
    {
    }

    /// The channel this key registers.
    abstract SelectableChannel channel();

    /// The selector this key belongs to.
    abstract Selector selector();

    /// Whether the key is valid: not cancelled, its channel and selector open.
    abstract bool isValid();

    /// Cancel the key: the selector drops it at its next selection.
    abstract void cancel();

    /// The interest set. Throws `CancelledKeyException` for a cancelled key.
    abstract int interestOps();

    /// Replace the interest set. Throws `IllegalArgumentException` for an op the channel doesn't support and
    /// `CancelledKeyException` for a cancelled key.
    abstract SelectionKey interestOps(int ops);

    /// Add `ops` to the interest set; the previous set.
    int interestOpsOr(int ops)
    {
        synchronized (this)
        {
            const oldVal = interestOps();
            interestOps(oldVal | ops);
            return oldVal;
        }
    }

    /// Keep only `ops` in the interest set; the previous set.
    int interestOpsAnd(int ops)
    {
        synchronized (this)
        {
            const oldVal = interestOps();
            interestOps(oldVal & ops);
            return oldVal;
        }
    }

    /// The ready set. Throws `CancelledKeyException` for a cancelled key.
    abstract int readyOps();

    /// Whether the channel is ready for reading.
    final bool isReadable()
    {
        return (readyOps() & OP_READ) != 0;
    }

    /// Whether the channel is ready for writing.
    final bool isWritable()
    {
        return (readyOps() & OP_WRITE) != 0;
    }

    /// Whether the channel finished or failed connecting.
    final bool isConnectable()
    {
        return (readyOps() & OP_CONNECT) != 0;
    }

    /// Whether the channel is ready to accept a connection.
    final bool isAcceptable()
    {
        return (readyOps() & OP_ACCEPT) != 0;
    }

    /// Attach `ob` (null to discard); the previous attachment.
    final Object attach(Object ob) nothrow @nogc
    {
        return attachment_.getAndSet(ob);
    }

    /// The attachment, or null.
    final Object attachment() nothrow @nogc
    {
        return attachment_.getVolatile();
    }
}
