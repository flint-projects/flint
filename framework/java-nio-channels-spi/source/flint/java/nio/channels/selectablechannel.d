/*
 * Copyright (c) 2000, 2018, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/SelectableChannel.java
// Modified by the Flint authors: a java-nio-channels-spi leaf, beside the spi classes it names.
module flint.java.nio.channels.selectablechannel;

import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.selector : Selector;
import flint.java.nio.channels.spi.abstractinterruptiblechannel : AbstractInterruptibleChannel;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;

@safe:

/++
Java's `SelectableChannel`: a channel a `Selector` can multiplex, in blocking or non-blocking mode. Leaf of
`flint:java-nio-channels-spi`: import `flint.java.nio.channels.selectablechannel`.
+/
abstract class SelectableChannel : AbstractInterruptibleChannel
{
    /// For subclasses.
    protected this()
    {
    }

    /// The provider that created this channel.
    abstract SelectorProvider provider();

    /// The operations this channel supports (`SelectionKey.OP_*`).
    abstract int validOps();

    /// Whether the channel is registered with at least one selector.
    abstract bool isRegistered();

    /// The key registering this channel with `sel`, or null.
    abstract SelectionKey keyFor(Selector sel);

    /++
    Register with `sel` for `ops`, attaching `att`, or update the existing key. Throws `ClosedChannelException`,
    `IllegalBlockingModeException` in blocking mode, `IllegalArgumentException` for an op outside `validOps`, and
    `ClosedSelectorException` or `IllegalSelectorException` from the selector.
    +/
    abstract SelectionKey register(Selector sel, int ops, Object att);

    /// `register(sel, ops, null)`.
    final SelectionKey register(Selector sel, int ops)
    {
        return register(sel, ops, null);
    }

    /// Switch blocking mode; this channel. Throws `IllegalBlockingModeException` to block while registered.
    abstract SelectableChannel configureBlocking(bool block);

    /// Whether the channel is in blocking mode (the default).
    abstract bool isBlocking();

    /// The object `register` and `configureBlocking` synchronize on.
    abstract Object blockingLock();
}
