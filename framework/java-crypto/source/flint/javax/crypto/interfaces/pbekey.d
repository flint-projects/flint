/*
 * Copyright (c) 2001, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/interfaces/
// PBEKey.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.interfaces.PBEKey`.
module flint.javax.crypto.interfaces.pbekey;

import flint.javax.crypto.secretkey : SecretKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.interfaces.PBEKey sha256:3dd3fcc54ab7c35bc3a8c0a55a558ae4e724a051a53f5df309aba37b6664ddeb
/// The interface to a PBE key.
interface PBEKey : SecretKey
{
    /// The class fingerprint that is set to indicate serialization compatibility since J2SE 1.4.
    enum long serialVersionUID = -1_430_015_993_304_333_921L;

    /// Returns the password. Note: this method should return a copy of the password. It is the caller's responsibility
    /// to zero out the password information after it is no longer needed.
    wchar[] getPassword();

    /// Returns the salt or null if not specified. Note: this method should return a copy of the salt. It is the
    /// caller's responsibility to zero out the salt information after it is no longer needed.
    byte[] getSalt();

    /// Returns the iteration count or 0 if not specified.
    int getIterationCount();
}
// port:end
