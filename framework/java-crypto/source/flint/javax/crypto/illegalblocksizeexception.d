/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// IllegalBlockSizeException.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.IllegalBlockSizeException`.
module flint.javax.crypto.illegalblocksizeexception;

import flint.java.security.generalsecurityexception : GeneralSecurityException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.IllegalBlockSizeException sha256:79200d09e5a51aa0d814baafcf58e181f7d564ee056eadb0ba7e77e900d11d02
/// This exception is thrown when the length of data provided to a block cipher is incorrect, i.e., does not match the
/// block size of the cipher.
class IllegalBlockSizeException : GeneralSecurityException
{
    /// Constructs an `IllegalBlockSizeException` with no detail message. A detail message is a `String` that describes
    /// this particular exception.
    this()
    {
        super();
    }

    /// Constructs an `IllegalBlockSizeException` with the specified detail message.
    this(string msg)
    {
        super(msg);
    }
}
// port:end
