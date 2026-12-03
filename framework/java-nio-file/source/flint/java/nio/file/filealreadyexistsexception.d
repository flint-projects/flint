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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/file/FileAlreadyExistsException.java
// Modified by the Flint authors: the message is formatted when the exception is made (D-JDK-3).

module flint.java.nio.file.filealreadyexistsexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.ioexception : CanonicalIOName;
import flint.java.nio.file.filesystemexception : FileSystemException;

@safe:

/// Thrown when an attempt is made to create a file or directory and a file of that name already exists.
@CanonicalName("flint.java.nio.file.FileAlreadyExistsException")
class FileAlreadyExistsException : FileSystemException
{
    mixin CanonicalIOName;

    /// Constructs an instance for `file` (may be null).
    this(string file, string file_ = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(file, file_, line);
    }

    /// Constructs an instance from the file, the other file (may be null) and the reason (may be null).
    this(string file, string other, string reason, string file_ = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(file, other, reason, file_, line);
    }
}
