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

@safe:

/++
`FileChannel.open` (`UnixChannelFactory.newFileChannel` and `UnixFileSystemProvider.newFileChannel`): the options'
flags, their defaults and checks, the open, and the JDK's exception for a failure.
+/
package(flint.java.nio.channels) FileChannel openFileChannel(imported!"flint.java.nio.file.path".Path path,
        scope const(imported!"flint.java.nio.file.standardopenoption".StandardOpenOption)[] options, bool noFollowLinks)
{
    import flint.java.lang.runtimeexception : IllegalArgumentException;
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
        throw new IllegalArgumentException("READ + APPEND not allowed");
    if (flags.append && flags.truncateExisting)
        throw new IllegalArgumentException("APPEND + TRUNCATE_EXISTING not allowed");
    const file = path.toString();
    enum int mode666 = 6 * 64 + 6 * 8 + 6; // UnixFileModeAttribute.ALL_READWRITE
    const opened = openChannel(file, flags, mode666);
    if (opened.failed)
        throwOpenFailure(file, opened.error, !flags.createNew && (flags.noFollowLinks || flags.deleteOnClose));
    return new FileChannelImpl(cast(int) opened.value, flags.read, flags.write, flags.append);
}

// UnixChannelFactory.Flags.toFlags for the standard options (SPARSE is ignored).
private imported!"flint.os.filechannel".ChannelOptions channelOptions(scope const(
        imported!"flint.java.nio.file.standardopenoption".StandardOpenOption)[] options) pure nothrow @nogc
{
    import flint.java.nio.file.standardopenoption : StandardOpenOption;
    import flint.os.filechannel : ChannelOptions;

    ChannelOptions flags;
    foreach (option; options) final switch (option)
    {
    case StandardOpenOption.READ:
        flags.read = true;
        break;
    case StandardOpenOption.WRITE:
        flags.write = true;
        break;
    case StandardOpenOption.APPEND:
        flags.append = true;
        break;
    case StandardOpenOption.TRUNCATE_EXISTING:
        flags.truncateExisting = true;
        break;
    case StandardOpenOption.CREATE:
        flags.create = true;
        break;
    case StandardOpenOption.CREATE_NEW:
        flags.createNew = true;
        break;
    case StandardOpenOption.DELETE_ON_CLOSE:
        flags.deleteOnClose = true;
        break;
    case StandardOpenOption.SPARSE:
        break;
    case StandardOpenOption.SYNC:
        flags.sync = true;
        break;
    case StandardOpenOption.DSYNC:
        flags.dataSync = true;
        break;
    }
    return flags;
}

// UnixChannelFactory's ELOOP message under NOFOLLOW_LINKS, else UnixException.translateToIOException(file, null).
private noreturn throwOpenFailure(string file, int error, bool noFollow)
{
    import flint.java.io.ioexception : IOException;
    import flint.java.nio.file.accessdeniedexception : AccessDeniedException;
    import flint.java.nio.file.filealreadyexistsexception : FileAlreadyExistsException;
    import flint.java.nio.file.filesystemexception : FileSystemException;
    import flint.java.nio.file.nosuchfileexception : NoSuchFileException;
    import flint.os.filechannel : ChannelFailure, channelFailure;
    import flint.os.file : fileErrorText;

    char[24] scratch;
    const reason = fileErrorText(error, scratch).idup;
    final switch (channelFailure(error))
    {
    case ChannelFailure.accessDenied:
        throw new AccessDeniedException(file, null, null);
    case ChannelFailure.notFound:
        throw new NoSuchFileException(file, null, null);
    case ChannelFailure.alreadyExists:
        throw new FileAlreadyExistsException(file, null, null);
    case ChannelFailure.loop:
        if (noFollow)
            throw new IOException(reason ~ " (NOFOLLOW_LINKS specified)");
        throw new FileSystemException(file, null, reason ~ " or unable to access attributes of symbolic link");
    case ChannelFailure.noMemory:
    case ChannelFailure.other:
        throw new FileSystemException(file, null, reason);
    }
}
