/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// CRL.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.CRL`.
module flint.java.security.cert.crl;

import flint.java.security.cert.certificate : Certificate;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.CRL sha256:905c4eaeba958cf1b3c603b6e887efc9bac7729bc486b677e61452d94a33331b
/// This class is an abstraction of certificate revocation lists (CRLs) that have different formats but important common
/// uses. For example, all CRLs share the functionality of listing revoked certificates, and can be queried on whether
/// they list a given certificate. Specialized CRL types can be defined by subclassing off of this abstract class.
abstract class CRL
{
    private string type;

    /// Creates a CRL of the specified type.
    protected this(string type)
    {
        this.type = type;
    }

    /// Returns the type of this CRL.
    final string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns a string representation of this CRL.
    override abstract string toString();

    /// Checks whether the given certificate is on this CRL.
    abstract bool isRevoked(Certificate cert);
}
// port:end
