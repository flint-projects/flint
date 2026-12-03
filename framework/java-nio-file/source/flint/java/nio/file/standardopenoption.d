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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/nio/file/StandardOpenOption.java
// Modified by the Flint authors: a plain D enum (R20); the OpenOption marker interface is not implemented, so the
// methods that take open options accept StandardOpenOption and LinkOption values.

module flint.java.nio.file.standardopenoption;

@safe:

/// The standard options for opening a file (`FileChannel.open`).
enum StandardOpenOption
{
    /// Open for read access.
    READ,
    /// Open for write access.
    WRITE,
    /// Write at the end of the file.
    APPEND,
    /// Truncate an existing file opened for writing to length 0.
    TRUNCATE_EXISTING,
    /// Create the file if it doesn't exist.
    CREATE,
    /// Create the file, failing if it exists.
    CREATE_NEW,
    /// Delete the file when it is closed (best effort).
    DELETE_ON_CLOSE,
    /// A hint for a sparse file; ignored by the default file system.
    SPARSE,
    /// Write every update of the content and metadata synchronously.
    SYNC,
    /// Write every update of the content synchronously.
    DSYNC,
}
