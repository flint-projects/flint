/*
 * Copyright (c) 2007, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Extension.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.Extension`.
module flint.java.security.cert.extension;

import flint.java.io.outputstream : OutputStream;


@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.Extension sha256:51e025d23798ea01bb968a8d655d492ece2f535b18305c557a9202300ed116af
/// This interface represents an X.509 extension. Extensions provide a means of associating additional attributes with
/// users or public keys and for managing a certification hierarchy. The extension format also allows communities to
/// define private extensions to carry information unique to those communities. Each extension contains an object
/// identifier, a criticality setting indicating whether it is a critical or a non-critical extension, and an ASN.1
/// DER-encoded value. Its ASN.1 definition is: Extension ::= SEQUENCE { extnId OBJECT IDENTIFIER, critical BOOLEAN
/// DEFAULT FALSE, extnValue OCTET STRING -- contains a DER encoding of a value -- of the type registered for use with
/// -- the extnId object identifier value } This interface is designed to provide access to a single extension, unlike
/// `java.security.cert.X509Extension` which is more suitable for accessing a set of extensions.
interface Extension
{
    /// Gets the extensions's object identifier.
    string getId();

    /// Gets the extension's criticality setting.
    bool isCritical();

    /// Gets the extensions's DER-encoded value. Note, this is the bytes that are encoded as an OCTET STRING. It does
    /// not include the OCTET STRING tag and length.
    byte[] getValue();

    /// Generates the extension's DER encoding and writes it to the output stream.
    void encode(OutputStream out_);
}
// port:end
