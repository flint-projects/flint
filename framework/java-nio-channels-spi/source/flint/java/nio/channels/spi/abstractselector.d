/*
 * Copyright (c) 2000, 2022, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/spi/AbstractSelector.java
// Modified by the Flint authors: closed is an atomic bool instead of a VarHandle; begin and end install the calling
// thread's interrupt wake through the Thread facade instead of AbstractInterruptibleChannel.blockedOn.
module flint.java.nio.channels.spi.abstractselector;

import core.atomic : atomicLoad, cas;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.selector : Selector;
import flint.java.nio.channels.spi.abstractselectablechannel : AbstractSelectableChannel;
import flint.java.nio.channels.spi.abstractselectionkey : AbstractSelectionKey;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;
import flint.java.util.set : Set;

@safe:

/// Java's `AbstractSelector`: the cancelled-key set, closing once, deregistration and interruptible selection.
abstract class AbstractSelector : Selector
{
    private shared bool closed_;
    private SelectorProvider provider_;
    private Set!SelectionKey cancelledKeys_;
    private ulong interruptToken_;

    /// A selector of `provider`.
    protected this(SelectorProvider provider)
    {
        import flint.java.util.hashset : HashSet;

        provider_ = provider;
        cancelledKeys_ = new HashSet!SelectionKey;
    }

    /// Java's package-private `cancel`: a key joins the cancelled-key set.
    package(flint.java.nio.channels) void cancel(SelectionKey k)
    {
        synchronized (cast(Object) cancelledKeys_)
            cancelledKeys_.add(k);
    }

    /// Close the selector once (`implCloseSelector`).
    final override void close()
    {
        if (cas(&closed_, false, true))
            implCloseSelector();
    }

    /// Close the selector for real: wake a selection in progress and deregister every key.
    protected abstract void implCloseSelector();

    /// Whether the selector is open.
    final override bool isOpen() nothrow @nogc
    {
        return !atomicLoad(closed_);
    }

    /// The provider that created this selector.
    final override SelectorProvider provider()
    {
        return provider_;
    }

    /// The cancelled-key set; lock it to use it.
    protected final Set!SelectionKey cancelledKeys()
    {
        return cancelledKeys_;
    }

    /// Register `ch` for `ops` with `att`: a new key.
    protected abstract SelectionKey register(AbstractSelectableChannel ch, int ops, Object att);

    /// `register` for `AbstractSelectableChannel.register`, which D's `protected` would not let call it.
    package(flint.java.nio.channels) SelectionKey registerChannel(AbstractSelectableChannel ch, int ops, Object att)
    {
        return register(ch, ops, att);
    }

    /// Remove `key` from its channel's key set and invalidate it.
    protected final void deregister(AbstractSelectionKey key)
    {
        if (auto channel = cast(AbstractSelectableChannel) key.channel())
            channel.removeKey(key);
    }

    /// Before a selection that may block: an interrupt of the calling thread wakes this selector (`wakeup`), at
    /// once when the thread is already interrupted.
    protected final void begin()
    {
        import flint.java.lang.thread : InterruptSink, Thread;

        auto state = Thread.currentThreadState();
        if (state is null)
            return;
        interruptToken_ = state.install(InterruptSink(&wakeOnInterrupt));
        if (state.isInterrupted())
            wakeup();
    }

    /// After the selection: remove the interrupt wake `begin` installed.
    protected final void end()
    {
        import flint.java.lang.thread : Thread;

        auto state = Thread.currentThreadState();
        if (state !is null && interruptToken_ != 0)
            state.retire(interruptToken_);
        interruptToken_ = 0;
    }

    /// Wake a selection from an interrupt; must not throw or allocate.
    protected abstract void wakeOnInterrupt() nothrow @nogc;
}
