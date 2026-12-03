/*
 * Copyright (c) 2000, 2022, Oracle and/or its affiliates. All rights reserved.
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
// LDAPCertStoreParameters.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.LDAPCertStoreParameters`.
module flint.java.security.cert.ldapcertstoreparameters;

import flint.java.security.cert.certstoreparameters : CertStoreParameters;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.LDAPCertStoreParameters sha256:8bd92907be49e075129e5076422932b02c4782edc3345fab760ca292d9a96854
/// Parameters used as input for the LDAP `CertStore` algorithm. This class is used to provide necessary configuration
/// parameters (server name and port number) to implementations of the LDAP `CertStore` algorithm. However, if you are
/// retrieving certificates or CRLs from an ldap URI as specified by RFC 5280, use the `URICertStoreParameters` instead,
/// as the URI may contain additional information such as the distinguished name that will help the LDAP CertStore find
/// the specific certificates and CRLs. Concurrent Access Unless otherwise specified, the methods defined in this class
/// are not thread-safe. Multiple threads that need to access a single object concurrently should synchronize amongst
/// themselves and provide the necessary locking. Multiple threads each manipulating separate objects need not
/// synchronize.
class LDAPCertStoreParameters : CertStoreParameters
{
    private enum int LDAP_DEFAULT_PORT = 389;
    private int port;
    private string serverName;

    /// Creates an instance of `LDAPCertStoreParameters` with the specified parameter values.
    this(string serverName, int port) pure nothrow @nogc
    {
        // port:translated java.security.cert.LDAPCertStoreParameters#<init>(String,int): B3 B9 B18
        this.serverName = serverName;
        this.port = port;
    }

    /// Creates an instance of `LDAPCertStoreParameters` with the specified server name and a default port of 389.
    this(string serverName) pure nothrow @nogc
    {
        // port:translated java.security.cert.LDAPCertStoreParameters#<init>(String): B3 B23
        this(serverName, LDAP_DEFAULT_PORT);
    }

    /// Creates an instance of `LDAPCertStoreParameters` with the default parameter values (server name "localhost",
    /// port 389).
    this() pure nothrow @nogc
    {
        // port:translated java.security.cert.LDAPCertStoreParameters#<init>(): B2 B3 B23
        this("localhost", LDAP_DEFAULT_PORT);
    }

    /// Returns the DNS name of the LDAP server.
    string getServerName() const pure nothrow @nogc
    {
        return this.serverName;
    }

    /// Returns the port number of the LDAP server.
    int getPort() const pure nothrow @nogc
    {
        return this.port;
    }

    /// Returns a copy of this object. Changes to the copy will not affect the original and vice versa. Note: this
    /// method currently performs a shallow copy of the object (simply calls `Object.clone()`). This may be changed in a
    /// future revision to perform a deep copy if new parameters are added that should not be shared.
    Any clone()
    {
        // port:body java.security.cert.LDAPCertStoreParameters#clone()
        // CertStoreParameters is Cloneable, so Object.clone succeeds: a shallow copy of the server name and port.
        // Any.ofObject with the class's D name, as Any.of would record it, without instantiating Any.of for this class.
        return Any.ofObject(new LDAPCertStoreParameters(serverName, port),
                "flint.java.security.cert.ldapcertstoreparameters.LDAPCertStoreParameters");
        // port:end-body
    }

    /// Returns a formatted string describing the parameters.
    override string toString()
    {
        // port:body java.security.cert.LDAPCertStoreParameters#toString()
        import flint.java.lang.string : decimal;

        return "LDAPCertStoreParameters: [\n  serverName: " ~ serverName ~ "\n  port: " ~ decimal(port) ~ "\n]";
        // port:end-body
    }
}
// port:end
