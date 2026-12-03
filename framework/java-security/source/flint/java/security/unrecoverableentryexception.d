/*
 * Copyright (c) 2003, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// UnrecoverableEntryException.java
// Modified by the Flint authors.

/// The Java type `java.security.UnrecoverableEntryException`.
module flint.java.security.unrecoverableentryexception;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.UnrecoverableEntryException sha256:207a6ced2f34d5db23fa840d906daea28101bf825b4b94a3aa1e6d6215308731
/// This exception is thrown if an entry in the keystore cannot be recovered.
class UnrecoverableEntryException : GeneralSecurityException
{
    /// Constructs an `UnrecoverableEntryException` with no detail message.
    this()
    {
        super();
    }

    /// Constructs an `UnrecoverableEntryException` with the specified detail message, which provides more information
    /// about why this exception has been thrown.
    this(string msg)
    {
        super(msg);
    }
}
// port:end
