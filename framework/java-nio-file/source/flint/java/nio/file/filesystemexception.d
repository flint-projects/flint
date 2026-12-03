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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/file/FileSystemException.java
// Modified by the Flint authors: the message is formatted when the exception is made (D-JDK-3).

module flint.java.nio.file.filesystemexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.ioexception : CanonicalIOName, IOException;

@safe:

/++
Thrown when a file system operation fails on one or two files. `getMessage` is the file, then " -> " and the other
file when there is one, then ": " and the reason when there is one; with neither file it is the reason.
+/
@CanonicalName("flint.java.nio.file.FileSystemException")
class FileSystemException : IOException
{
    mixin CanonicalIOName;

    private string fileName_;
    private string other_;
    private string reason_;

    /// Constructs an instance for `file` (may be null), with no other file and no reason.
    this(string file, string file_ = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(file, null, null, file_, line);
    }

    /// Constructs an instance from the file, the other file and the reason, each of which may be null.
    this(string file, string other, string reason, string file_ = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(formatMessage(file, other, reason), file_, line);
        this.fileName_ = file;
        this.other_ = other;
        this.reason_ = reason;
    }

    /// The file used to create this exception, or null.
    final string getFile() const pure nothrow @nogc
    {
        return fileName_;
    }

    /// The other file used to create this exception, or null.
    final string getOtherFile() const pure nothrow @nogc
    {
        return other_;
    }

    /// The reason the operation failed, or null.
    final string getReason() const pure nothrow @nogc
    {
        return reason_;
    }

    /// The detail message, formatted at construction (D-JDK-3).
    override string getMessage() const pure nothrow @nogc
    {
        return super.getMessage();
    }

    private static string formatMessage(string file, string other, string reason) pure nothrow
    {
        if (file is null && other is null)
            return reason;
        string message;
        if (file !is null)
            message ~= file;
        if (other !is null)
            message ~= " -> " ~ other;
        if (reason !is null)
            message ~= ": " ~ reason;
        return message is null ? "" : message;
    }
}
