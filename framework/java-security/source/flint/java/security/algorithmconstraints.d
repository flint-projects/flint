/*
 * Copyright (c) 2010, 2022, Oracle and/or its affiliates. All rights reserved.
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
// AlgorithmConstraints.java
// Modified by the Flint authors.

/// The Java type `java.security.AlgorithmConstraints`.
module flint.java.security.algorithmconstraints;

import flint.java.util.set : Set;



@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.AlgorithmConstraints sha256:09c9dfb95676fffdd2fb45a723e0b696ddfa03d449db408a9c70ccde24489b26
/// This interface specifies constraints for cryptographic algorithms, keys (key sizes), and other algorithm parameters.
/// `AlgorithmConstraints` objects are immutable. An implementation of this interface should not provide methods that
/// can change the state of an instance once it has been created. Note that `AlgorithmConstraints` can be used to
/// represent the restrictions described by the security properties `jdk.certpath.disabledAlgorithms` and
/// `jdk.tls.disabledAlgorithms`, or could be used by a concrete `PKIXCertPathChecker` to check whether a specified
/// certificate in the certification path contains the required algorithm constraints.
interface AlgorithmConstraints
{
    // port:pending java.security.AlgorithmConstraints#permits(Set,Key): type java.security.CryptoPrimitive is not mapped to a D symbol

    // port:pending java.security.AlgorithmConstraints#permits(Set,String,AlgorithmParameters): type java.security.CryptoPrimitive is not mapped to a D symbol

    // port:pending java.security.AlgorithmConstraints#permits(Set,String,Key,AlgorithmParameters): type java.security.CryptoPrimitive is not mapped to a D symbol
}
// port:end
