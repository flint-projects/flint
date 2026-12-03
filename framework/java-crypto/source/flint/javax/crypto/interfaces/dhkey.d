/*
 * Copyright (c) 1997, 2007, Oracle and/or its affiliates. All rights reserved.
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
// DHKey.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.interfaces.DHKey`.
module flint.javax.crypto.interfaces.dhkey;

import flint.javax.crypto.spec.dhparameterspec : DHParameterSpec;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.interfaces.DHKey sha256:2eb8a302a6286bbe4a90c276fae7260b9915241c3a3165caa42d7491e3e0c777
/// The interface to a Diffie-Hellman key.
interface DHKey
{
    /// Returns the key parameters.
    DHParameterSpec getParams();
}
// port:end
