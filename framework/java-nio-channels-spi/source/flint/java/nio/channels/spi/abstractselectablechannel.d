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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/spi/AbstractSelectableChannel.java
// Modified by the Flint authors: keyLock and regLock are private objects locked with D's monitor; no forEach.
module flint.java.nio.channels.spi.abstractselectablechannel;

import core.atomic : atomicLoad, atomicStore;
import flint.java.nio.channels.selectablechannel : SelectableChannel;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.selector : Selector;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;

@safe:

/// Java's `AbstractSelectableChannel`: the keys a channel holds, registration and blocking mode.
abstract class AbstractSelectableChannel : SelectableChannel
{
    private SelectorProvider provider_;
    private SelectionKey[] keys_;
    private int keyCount_;
    private Object keyLock_;
    private Object regLock_;
    private shared bool nonBlocking_;

    /// A channel of `provider`.
    protected this(SelectorProvider provider)
    {
        provider_ = provider;
        keyLock_ = new Object;
        regLock_ = new Object;
    }

    /// The provider that created this channel.
    final override SelectorProvider provider()
    {
        return provider_;
    }

    private void addKey(SelectionKey k)
    {
        size_t i;
        if (keys_ !is null && keyCount_ < keys_.length)
        {
            for (i = 0; i < keys_.length; i++)
                if (keys_[i] is null)
                    break;
        }
        else if (keys_ is null)
            keys_ = new SelectionKey[2];
        else
        {
            keys_.length = keys_.length * 2;
            i = keyCount_;
        }
        keys_[i] = k;
        keyCount_++;
    }

    private SelectionKey findKey(Selector sel)
    {
        foreach (key; keys_)
            if (key !is null && key.selector() is sel)
                return key;
        return null;
    }

    /// Java's package-private `removeKey`: drop `k` and invalidate it (`AbstractSelector.deregister`).
    package(flint.java.nio.channels) void removeKey(SelectionKey k)
    {
        import flint.java.nio.channels.spi.abstractselectionkey : AbstractSelectionKey;

        synchronized (keyLock_)
        {
            foreach (ref key; keys_)
                if (key is k)
                {
                    key = null;
                    keyCount_--;
                }
            if (auto selectionKey = cast(AbstractSelectionKey) k)
                selectionKey.invalidate();
        }
    }

    private bool haveValidKeys()
    {
        synchronized (keyLock_)
        {
            if (keyCount_ == 0)
                return false;
            foreach (key; keys_)
                if (key !is null && key.isValid())
                    return true;
            return false;
        }
    }

    /// Whether at least one selector holds a key for this channel.
    final override bool isRegistered()
    {
        synchronized (keyLock_)
            return keyCount_ != 0;
    }

    /// The key registering this channel with `sel`, or null.
    final override SelectionKey keyFor(Selector sel)
    {
        synchronized (keyLock_)
            return findKey(sel);
    }

    alias register = SelectableChannel.register;

    /// Register with `sel`, or update the existing key (see `SelectableChannel.register`).
    final override SelectionKey register(Selector sel, int ops, Object att)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;
        import flint.java.nio.channels.illegalblockingmodeexception : IllegalBlockingModeException;
        import flint.java.nio.channels.spi.abstractselector : AbstractSelector;

        if ((ops & ~validOps()) != 0)
            throw new IllegalArgumentException;
        if (!isOpen())
            throw new ClosedChannelException;
        synchronized (regLock_)
        {
            if (isBlocking())
                throw new IllegalBlockingModeException;
            synchronized (keyLock_)
            {
                if (!isOpen())
                    throw new ClosedChannelException;
                auto k = findKey(sel);
                if (k !is null)
                {
                    k.attach(att);
                    k.interestOps(ops);
                }
                else
                {
                    k = registerWith(sel, ops, att);
                    addKey(k);
                }
                return k;
            }
        }
    }

    // `((AbstractSelector) sel).register(this, ops, att)`: a selector of another kind is an IllegalSelectorException.
    private SelectionKey registerWith(Selector sel, int ops, Object att)
    {
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.nio.channels.illegalselectorexception : IllegalSelectorException;
        import flint.java.nio.channels.spi.abstractselector : AbstractSelector;

        if (sel is null)
            throw new NullPointerException;
        auto selector = cast(AbstractSelector) sel;
        if (selector is null)
            throw new IllegalSelectorException;
        return selector.registerChannel(this, ops, att);
    }

    /// Close the channel (`implCloseSelectableChannel`), then cancel every key.
    protected final override void implCloseChannel()
    {
        implCloseSelectableChannel();
        SelectionKey[] copyOfKeys;
        synchronized (keyLock_)
            copyOfKeys = keys_.dup;
        foreach (k; copyOfKeys)
            if (k !is null)
                k.cancel();
    }

    /// Close the channel itself.
    protected abstract void implCloseSelectableChannel();

    /// Whether the channel is in blocking mode.
    final override bool isBlocking() nothrow @nogc
    {
        return !atomicLoad(nonBlocking_);
    }

    /// The object `register` and `configureBlocking` lock.
    final override Object blockingLock() nothrow @nogc
    {
        return regLock_;
    }

    /// Switch blocking mode (`implConfigureBlocking`). Throws `ClosedChannelException` and, to block while a valid
    /// key exists, `IllegalBlockingModeException`.
    final override SelectableChannel configureBlocking(bool block)
    {
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;
        import flint.java.nio.channels.illegalblockingmodeexception : IllegalBlockingModeException;

        synchronized (regLock_)
        {
            if (!isOpen())
                throw new ClosedChannelException;
            const blocking = !atomicLoad(nonBlocking_);
            if (block != blocking)
            {
                if (block && haveValidKeys())
                    throw new IllegalBlockingModeException;
                implConfigureBlocking(block);
                atomicStore(nonBlocking_, !block);
            }
        }
        return this;
    }

    /// Switch the channel's own blocking mode.
    protected abstract void implConfigureBlocking(bool block);
}
