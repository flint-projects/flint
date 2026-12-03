/*
 * Copyright (c) 2003, 2021, Oracle and/or its affiliates. All rights reserved.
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
// AuthProvider.java
// Modified by the Flint authors.

/// The Java type `java.security.AuthProvider`.
module flint.java.security.authprovider;

import flint.java.lang.double_ : Double;
import flint.java.security.provider : Provider;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.AuthProvider sha256:14ab6152329a0e52e1cee1d0431760a949ddd2271ca0d71f7f0681815734588e
/// This class defines login and logout methods for a provider. While callers may invoke `login` directly, the provider
/// may also invoke `login` on behalf of callers if it determines that a login must be performed prior to certain
/// operations.
abstract class AuthProvider : Provider
{
    /// Constructs a provider with the specified name, version number, and information.
    deprecated("since 9") protected this(string name, double version_, string info)
    {
        // port:translated java.security.AuthProvider#<init>(String,double,String): B3 B12 B23
        super(name, Double.toString(version_), info);
    }

    /// Constructs a provider with the specified name, version string, and information.
    protected this(string name, string versionStr, string info)
    {
        super(name, versionStr, info);
    }

    /// Log out from this provider.
    abstract void logout();

    // port:pending java.security.AuthProvider#login(Subject,CallbackHandler): type javax.security.auth.Subject is not mapped to a D symbol

    // port:pending java.security.AuthProvider#setCallbackHandler(CallbackHandler): type javax.security.auth.callback.CallbackHandler is not mapped to a D symbol
}
// port:end
