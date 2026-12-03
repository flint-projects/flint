/*
 * Copyright (c) 2007, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/file/Files.java
// Modified by the Flint authors: only the metadata and access predicates that the Spring
// resource loaders use are ported here. The operations return through flint.os.path's
// Result, and failures become Java's boolean result or IOException at this boundary.
// Windows metadata support is deferred to the native GetFileAttributesExW slice, so on
// Windows a throwing operation reports UnsupportedOperationException.

module flint.java.nio.file.files;

import flint.java.io.ioexception : IOException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.nio.file.attribute.filetime : FileTime;
import flint.java.nio.file.linkoption : LinkOption;
import flint.java.nio.file.path : Path;
import flint.java.util.concurrent : TimeUnit;
import flint.os.path : FileAccess, PathFailure, PathInfo, PathKind, PathLinkMode, checkFileAccess, fileStatus;

@safe:

private template allLinkOptions(Options...)
{
    static if (Options.length == 0)
        enum allLinkOptions = true;
    else
        enum allLinkOptions = is(Options[0] == LinkOption) && allLinkOptions!(Options[1 .. $]);
}

/// Java's `Files` on the default provider.
struct Files
{
    /// Whether the file exists. A failure to determine existence reports false, as Java does.
    static bool exists(Path path, scope const(LinkOption)[] options = null)
    {
        requirePath(path);
        PathFailure failure;
        return fileStatus(path.toString(), linkMode(options), failure).ok();
    }

    /// `Files.exists` with the options supplied as separate arguments (R7).
    static bool exists(Options...)(Path path, Options options)
            if (Options.length && allLinkOptions!Options)
    {
        LinkOption[Options.length] values = [options];
        return exists(path, values[]);
    }

    /// Whether the file is known not to exist. An indeterminate failure reports false.
    static bool notExists(Path path, scope const(LinkOption)[] options = null)
    {
        requirePath(path);
        PathFailure failure;
        auto result = fileStatus(path.toString(), linkMode(options), failure);
        return !result.ok() && failure == PathFailure.notFound;
    }

    /// `Files.notExists` with the options supplied as separate arguments (R7).
    static bool notExists(Options...)(Path path, Options options)
            if (Options.length && allLinkOptions!Options)
    {
        LinkOption[Options.length] values = [options];
        return notExists(path, values[]);
    }

    /// Whether the file is readable by the process identity.
    static bool isReadable(Path path)
    {
        requirePath(path);
        PathFailure failure;
        return checkFileAccess(path.toString(), FileAccess.read, failure).ok();
    }

    /// Whether the file is a directory.
    static bool isDirectory(Path path, scope const(LinkOption)[] options = null)
    {
        requirePath(path);
        PathFailure failure;
        auto result = fileStatus(path.toString(), linkMode(options), failure);
        return result.ok() && result.value.kind == PathKind.directory;
    }

    /// `Files.isDirectory` with the options supplied as separate arguments (R7).
    static bool isDirectory(Options...)(Path path, Options options)
            if (Options.length && allLinkOptions!Options)
    {
        LinkOption[Options.length] values = [options];
        return isDirectory(path, values[]);
    }

    /// Whether the file is a regular file with content.
    static bool isRegularFile(Path path, scope const(LinkOption)[] options = null)
    {
        requirePath(path);
        PathFailure failure;
        auto result = fileStatus(path.toString(), linkMode(options), failure);
        return result.ok() && result.value.kind == PathKind.regular;
    }

    /// `Files.isRegularFile` with the options supplied as separate arguments (R7).
    static bool isRegularFile(Options...)(Path path, Options options)
            if (Options.length && allLinkOptions!Options)
    {
        LinkOption[Options.length] values = [options];
        return isRegularFile(path, values[]);
    }

    /// Whether the file is a symbolic link. Java always inspects the link itself.
    static bool isSymbolicLink(Path path)
    {
        requirePath(path);
        PathFailure failure;
        auto result = fileStatus(path.toString(), PathLinkMode.noFollow, failure);
        return result.ok() && result.value.kind == PathKind.symbolicLink;
    }

    /// The size in bytes. Throws `IOException` when the metadata cannot be read.
    static long size(Path path)
    {
        requirePath(path);
        return readStatus(path, PathLinkMode.follow, PathFailure.ioError).size;
    }

    /// The last-modified time. Throws `IOException` when the metadata cannot be read.
    static FileTime getLastModifiedTime(Path path, scope const(LinkOption)[] options = null)
    {
        requirePath(path);
        auto info = readStatus(path, linkMode(options), PathFailure.ioError);
        return FileTime.from(epochNanos(info.modifiedSeconds, info.modifiedNanoseconds), TimeUnit.NANOSECONDS);
    }

    /// `Files.getLastModifiedTime` with the options supplied as separate arguments (R7).
    static FileTime getLastModifiedTime(Options...)(Path path, Options options)
            if (Options.length && allLinkOptions!Options)
    {
        LinkOption[Options.length] values = [options];
        return getLastModifiedTime(path, values[]);
    }

    private static void requirePath(Path path)
    {
        if (path is null)
            throw new NullPointerException;
    }

    private static PathLinkMode linkMode(scope const(LinkOption)[] options) pure nothrow @nogc
    {
        foreach (option; options)
            if (option == LinkOption.NOFOLLOW_LINKS)
                return PathLinkMode.noFollow;
        return PathLinkMode.follow;
    }

    private static PathInfo readStatus(Path path, PathLinkMode links, PathFailure unknown)
    {
        PathFailure failure;
        auto result = fileStatus(path.toString(), links, failure);
        if (result.ok())
            return result.value;
        if (failure == PathFailure.unsupported)
            throw new UnsupportedOperationException("file metadata is unavailable on this platform");
        throw new IOException(failureMessage(path.toString(), failure == PathFailure.none ? unknown : failure));
    }

    private static long epochNanos(long seconds, uint nanoseconds) pure nothrow @nogc
    {
        enum long nanosPerSecond = 1_000_000_000L;
        if (seconds > long.max / nanosPerSecond)
            return long.max;
        if (seconds < long.min / nanosPerSecond)
            return long.min;
        return seconds * nanosPerSecond + nanoseconds;
    }

    private static string failureMessage(string path, PathFailure failure)
    {
        immutable string suffix = failureSuffix(failure);
        return suffix.length == 0 ? path : path ~ suffix;
    }

    private static string failureSuffix(PathFailure failure) pure nothrow @nogc
    {
        switch (failure)
        {
        case PathFailure.notFound:
            return ": No such file or directory";
        case PathFailure.notDirectory:
            return ": Not a directory";
        case PathFailure.accessDenied:
            return ": Permission denied";
        case PathFailure.loop:
            return ": Too many levels of symbolic links";
        case PathFailure.nameTooLong:
            return ": File name too long";
        case PathFailure.invalid:
            return ": Invalid argument";
        case PathFailure.ioError:
            return ": I/O error";
        case PathFailure.unsupported:
            return ": Unsupported operation";
        default:
            return "";
        }
    }
}
