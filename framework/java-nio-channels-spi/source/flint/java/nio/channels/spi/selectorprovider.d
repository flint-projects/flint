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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/spi/SelectorProvider.java
// Modified by the Flint authors: provider() returns a new default provider object per call (no module-level mutable
// state); the datagram, socket and server-socket channels and inheritedChannel are not declared.
module flint.java.nio.channels.spi.selectorprovider;

import flint.java.nio.channels.pipe : Pipe;
import flint.java.nio.channels.spi.abstractselector : AbstractSelector;

@safe:

/++
Java's `SelectorProvider`: the factory for selectors and selectable channels. The default provider's selector is
`flint.engine.reactor.poller` and its pipe an OS pipe.

Adapted: `provider()` returns a new, stateless default provider on each call, as `Runtime.getRuntime` does; every
default provider answers alike. It is a `()` template, so only programs that use it link the implementation. Only
`openPipe` and `openSelector` are declared: the network channels are not ported yet.
+/
abstract class SelectorProvider
{
    /// For subclasses.
    protected this() pure nothrow @nogc
    {
    }

    /// The default provider.
    static SelectorProvider provider()()
    {
        import flint.java.nio.channels.spi.internal.pollselector : DefaultSelectorProvider;

        return new DefaultSelectorProvider;
    }

    /// A new pipe.
    abstract Pipe openPipe();

    /// A new selector.
    abstract AbstractSelector openSelector();
}
