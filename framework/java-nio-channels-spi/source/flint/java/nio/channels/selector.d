/*
 * Copyright (c) 2000, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/Selector.java
// Modified by the Flint authors: a java-nio-channels-spi leaf; the select(Consumer) forms are not declared.
module flint.java.nio.channels.selector;

import flint.java.io.closeable : Closeable;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;
import flint.java.util.set : Set;

@safe:

/++
Java's `Selector`: a multiplexor of `SelectableChannel`s, over `flint.engine.reactor.poller` (epoll on Linux, kqueue
on macOS) in the default provider. Leaf of `flint:java-nio-channels-spi`: import `flint.java.nio.channels.selector`.

`open` is a `()` template, so only programs that open a selector link the provider and its engine. The
`select(Consumer)` and `selectNow(Consumer)` forms are not declared.
+/
abstract class Selector : Closeable
{
    /// For subclasses.
    protected this()
    {
    }

    /// A new selector from the default provider (`SelectorProvider.provider().openSelector()`).
    static Selector open()()
    {
        return SelectorProvider.provider().openSelector();
    }

    /// Whether the selector is open.
    abstract bool isOpen();

    /// The provider that created this selector.
    abstract SelectorProvider provider();

    /// The key set: not modifiable. Throws `ClosedSelectorException` once closed.
    abstract Set!SelectionKey keys();

    /// The selected-key set: keys can be removed, not added. Throws `ClosedSelectorException` once closed.
    abstract Set!SelectionKey selectedKeys();

    /// Select without waiting; the number of keys whose ready sets were updated.
    abstract int selectNow();

    /// Select, waiting at most `timeout` milliseconds (0: without limit). Throws `IllegalArgumentException` for a
    /// negative timeout.
    abstract int select(long timeout);

    /// Select, waiting until a channel is ready, `wakeup` is called or the thread is interrupted.
    abstract int select();

    /// End the current or next selection at once; this selector.
    abstract Selector wakeup();

    /// Close the selector, deregistering every key.
    abstract void close();
}
