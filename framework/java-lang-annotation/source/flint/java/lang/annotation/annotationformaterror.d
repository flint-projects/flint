/*
 * Copyright (c) 2004, 2019, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/annotation/
// AnnotationFormatError.java
// Modified by the Flint authors.

/// The Java type `java.lang.annotation.AnnotationFormatError`.
module flint.java.lang.annotation.annotationformaterror;

import flint.java.lang.error : Error_;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.lang.annotation.AnnotationFormatError sha256:2a5259f80d3be76b3abf9d0a9bbbb5f86edabd7388f3535ec8df02a04955bf8d
/// Thrown when the annotation parser attempts to read an annotation from a class file and determines that the
/// annotation is malformed. This error can be thrown by the `API used to read annotations reflectively`.
class AnnotationFormatError : Error_
{
    /// Constructs a new `AnnotationFormatError` with the specified detail message.
    this(string message)
    {
        super(message);
    }

    /// Constructs a new `AnnotationFormatError` with the specified detail message and cause. Note that the detail
    /// message associated with `cause` is not automatically incorporated in this error's detail message.
    this(string message, Throwable cause)
    {
        super(message, cause);
    }

    /// Constructs a new `AnnotationFormatError` with the specified cause and a detail message of `(cause == null ? null
    /// : cause.toString())` (which typically contains the class and detail message of `cause`).
    this(Throwable cause)
    {
        super(cause);
    }
}
// port:end
