/*
 * Copyright (c) 2016, Oracle and/or its affiliates. All rights reserved.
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
// SecureRandomParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.SecureRandomParameters`.
module flint.java.security.securerandomparameters;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.SecureRandomParameters sha256:27ffdb88a7e29d2ff85511a7ea47152a80d63da9c51f8f0de56fc43d20af8493
/// A marker interface for parameters used in various `SecureRandom` methods. Some `SecureRandom` implementations might
/// require additional operational parameters. Objects of classes which implement this interface can be passed to those
/// implementations that support them.
interface SecureRandomParameters
{
}
// port:end
