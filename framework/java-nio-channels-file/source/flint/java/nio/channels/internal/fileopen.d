/*
 * Copyright (c) 2000, 2024, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/unix/classes/sun/nio/fs/UnixChannelFactory.java and UnixException.java
// Modified by the Flint authors: FileChannel.open's flags, checks and exceptions over flint.os.filechannel.
/++
`FileChannel.open` over the `os.filechannel` engine. Internal to `flint:java-nio-channels-file`: only
`FileChannel.open`'s instances import it, so programs that don't open files by path don't link it.
+/
module flint.java.nio.channels.internal.fileopen;

import flint.java.nio.channels.filechannel : FileChannel;
import flint.java.nio.channels.internal.filechannelimpl : FileChannelImpl, throwNull;
import flint.java.nio.file.path : Path;
import flint.java.nio.file.standardopenoption : StandardOpenOption;
import flint.os.filechannel : ChannelOptions;

@safe:

/++
`FileChannel.open` (`UnixChannelFactory.newFileChannel` and `UnixFileSystemProvider.newFileChannel`): the options'
flags, their defaults and checks, the open, and the JDK's exception for a failure.
+/
package(flint.java.nio.channels) FileChannel openFileChannel(Path path,
        scope const(StandardOpenOption)[] options, bool noFollowLinks)
{
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;
    import flint.os.filechannel : openChannel;

    if (path is null)
        throwNull();
    auto flags = channelOptions(options);
    flags.noFollowLinks = noFollowLinks;
    if (!flags.read && !flags.write)
    {
        if (flags.append)
            flags.write = true;
        else
            flags.read = true;
    }
    if (flags.read && flags.append)
        throwIllegal("READ + APPEND not allowed");
    if (flags.append && flags.truncateExisting)
        throwIllegal("APPEND + TRUNCATE_EXISTING not allowed");
    const file = path.toString();
    enum int mode666 = 6 * 64 + 6 * 8 + 6; // UnixFileModeAttribute.ALL_READWRITE
    const opened = openChannel(file, flags, mode666);
    if (opened.failed)
        throwOpenFailure(file, opened.error, !flags.createNew && (flags.noFollowLinks || flags.deleteOnClose));
    return new FileChannelImpl(cast(int) opened.value, flags.read, flags.write, flags.append);
}

// UnixChannelFactory.Flags.toFlags for the standard options (SPARSE is ignored).
private ChannelOptions channelOptions(scope const(StandardOpenOption)[] options) pure nothrow @nogc
{
    // ChannelOptions' field of each StandardOpenOption in declaration order; SPARSE (-1) is ignored.
    static immutable byte[StandardOpenOption.max + 1] field = [0, 1, 2, 3, 4, 5, 7, -1, 8, 9];
    ChannelOptions flags;
    foreach (option; options)
    {
        const at = field[option];
        static foreach (i; 0 .. ChannelOptions.tupleof.length)
            if (at == i)
                flags.tupleof[i] = true;
    }
    return flags;
}

// UnixChannelFactory's ELOOP message under NOFOLLOW_LINKS, else UnixException.translateToIOException(file, null).
private noreturn throwOpenFailure(string file, int error, bool noFollow)
{
    import flint.java.io.ioexception : IOException;
    import flint.java.nio.file.accessdeniedexception : AccessDeniedException;
    import flint.java.nio.file.filealreadyexistsexception : FileAlreadyExistsException;
    import flint.java.nio.file.nosuchfileexception : NoSuchFileException;
    import flint.os.filechannel : ChannelFailure, channelFailure;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    const reason = fileErrorText(error, scratch).idup;
    const failure = channelFailure(error);
    if (failure == ChannelFailure.accessDenied)
        throw new AccessDeniedException(file, null, null);
    if (failure == ChannelFailure.notFound)
        throw new NoSuchFileException(file, null, null);
    if (failure == ChannelFailure.alreadyExists)
        throw new FileAlreadyExistsException(file, null, null);
    if (failure == ChannelFailure.loop && noFollow)
        throw new IOException(reason ~ " (NOFOLLOW_LINKS specified)");
    if (failure == ChannelFailure.loop)
        throwFileSystem(file, reason ~ " or unable to access attributes of symbolic link");
    throwFileSystem(file, reason);
}

pragma(inline, false) private noreturn throwFileSystem(string file, string reason)
{
    import flint.java.nio.file.filesystemexception : FileSystemException;

    throw new FileSystemException(file, null, reason);
}

pragma(inline, false) private noreturn throwIllegal(string message)
{
    import flint.java.lang.illegalargumentexception : IllegalArgumentException;

    throw new IllegalArgumentException(message);
}
