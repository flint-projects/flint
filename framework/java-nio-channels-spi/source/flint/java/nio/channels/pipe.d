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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/Pipe.java
// Modified by the Flint authors: a java-nio-channels-spi leaf.
module flint.java.nio.channels.pipe;

import flint.java.nio.channels.gatheringbytechannel : GatheringByteChannel;
import flint.java.nio.channels.scatteringbytechannel : ScatteringByteChannel;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.spi.abstractselectablechannel : AbstractSelectableChannel;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;

@safe:

/++
Java's `Pipe`: a one-way channel pair, a writable sink and a readable source, each selectable. The default provider's
pipe is an OS pipe (`flint.os.pipe`). Leaf of `flint:java-nio-channels-spi`: import `flint.java.nio.channels.pipe`.
`open` is a `()` template.
+/
abstract class Pipe
{
    /// The readable end of a pipe.
    abstract static class SourceChannel : AbstractSelectableChannel, ScatteringByteChannel
    {
        /// A source channel of `provider`.
        protected this(SelectorProvider provider)
        {
            super(provider);
        }

        /// `SelectionKey.OP_READ`.
        override int validOps()
        {
            return SelectionKey.OP_READ;
        }
    }

    /// The writable end of a pipe.
    abstract static class SinkChannel : AbstractSelectableChannel, GatheringByteChannel
    {
        /// A sink channel of `provider`.
        protected this(SelectorProvider provider)
        {
            super(provider);
        }

        /// `SelectionKey.OP_WRITE`.
        override int validOps()
        {
            return SelectionKey.OP_WRITE;
        }
    }

    /// For subclasses.
    protected this()
    {
    }

    /// The readable end.
    abstract SourceChannel source();

    /// The writable end.
    abstract SinkChannel sink();

    /// A new pipe from the default provider (`SelectorProvider.provider().openPipe()`).
    static Pipe open()()
    {
        return SelectorProvider.provider().openPipe();
    }
}
