/*
 * Copyright (c) 2003, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/interfaces/
// ECKey.java
// Modified by the Flint authors.

/// The Java type `java.security.interfaces.ECKey`.
module flint.java.security.interfaces.eckey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.interfaces.ECKey sha256:ca2a03d34b76c0f4c7952c1a38ff7b960f64fcfbcf5f921993f79cc74571221d
/// The interface to an elliptic curve (EC) key.
interface ECKey
{
    // port:pending java.security.interfaces.ECKey#getParams(): type java.security.spec.ECParameterSpec is not mapped to a D symbol
}
// port:end
