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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/channels/Channels.java
// Modified by the Flint authors: a flint:java-nio-channels-file leaf; the stream/channel adapters only (no asynchronous channels, readers or writers).
module flint.java.nio.channels.channels;

import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.nio.channels.readablebytechannel : ReadableByteChannel;
import flint.java.nio.channels.writablebytechannel : WritableByteChannel;

@safe:

/++
Java's `Channels`: adapters between streams and channels. Leaf of `flint:java-nio-channels-file`: import
`flint.java.nio.channels.channels`. The `AsynchronousByteChannel` streams and the charset `newReader`/`newWriter`
are not declared yet (no asynchronous channels; no `Reader`, and `Writer` over a `CharsetEncoder` is pending).
+/
final class Channels
{
    private this() pure nothrow @nogc
    {
    }

    /// A stream that reads from `ch`; closing it closes `ch`. Throws `NullPointerException` "ch".
    static InputStream newInputStream(ReadableByteChannel ch)
    {
        import flint.java.nio.channels.internal.streams : ChannelInputStream, throwNull;

        if (ch is null)
            throwNull("ch");
        return new ChannelInputStream(ch);
    }

    /// A stream that writes to `ch`; closing it closes `ch`. Throws `NullPointerException` "ch".
    static OutputStream newOutputStream(WritableByteChannel ch)
    {
        import flint.java.nio.channels.internal.streams : ChannelOutputStream, throwNull;

        if (ch is null)
            throwNull("ch");
        return new ChannelOutputStream(ch);
    }

    /// A channel that reads from `in_` (R19); a `FileInputStream`'s own channel. Throws `NullPointerException` "in".
    static ReadableByteChannel newChannel(InputStream in_)
    {
        import flint.java.io.fileinputstream : FileInputStream;
        import flint.java.nio.channels.filechannel : getChannel;
        import flint.java.nio.channels.internal.streams : ReadableByteChannelImpl, throwNull;

        if (in_ is null)
            throwNull("in");
        if (typeid(in_) is typeid(FileInputStream))
            return (cast(FileInputStream) in_).getChannel();
        return new ReadableByteChannelImpl(in_);
    }

    /// A channel that writes to `out_` (R19); a `FileOutputStream`'s own channel. Throws `NullPointerException`
    /// "out".
    static WritableByteChannel newChannel(OutputStream out_)
    {
        import flint.java.io.fileoutputstream : FileOutputStream;
        import flint.java.nio.channels.filechannel : getChannel;
        import flint.java.nio.channels.internal.streams : WritableByteChannelImpl, throwNull;

        if (out_ is null)
            throwNull("out");
        if (typeid(out_) is typeid(FileOutputStream))
            return (cast(FileOutputStream) out_).getChannel();
        return new WritableByteChannelImpl(out_);
    }
}
