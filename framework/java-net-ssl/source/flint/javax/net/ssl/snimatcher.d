/*
 * Copyright (c) 2012, 2021, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/net/ssl/
// SNIMatcher.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SNIMatcher`.
module flint.javax.net.ssl.snimatcher;

import flint.javax.net.ssl.sniservername : SNIServerName;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SNIMatcher sha256:0b37dde78ef64df77b2f6a32936013792f0e3998a5f3c02bd17282b4af37393f
/// Instances of this class represent a matcher that performs match operations on an `SNIServerName` instance. <P>
/// Servers can use Server Name Indication (SNI) information to decide if specific `SSLSocket` or `SSLEngine` instances
/// should accept a connection. For example, when multiple "virtual" or "name-based" servers are hosted on a single
/// underlying network address, the server application can use SNI information to determine whether this server is the
/// exact server that the client wants to access. Instances of this class can be used by a server to verify the
/// acceptable server names of a particular type, such as host names. <P> `SNIMatcher` objects are immutable. Subclasses
/// should not provide methods that can change the state of an instance once it has been created.
abstract class SNIMatcher
{
    private int type;

    /// Creates an `SNIMatcher` using the specified server name type.
    protected this(int type) pure
    {
        // port:translated javax.net.ssl.SNIMatcher#<init>(int): B2 B3 B5 B7 B9 B11
        if (type < 0)
        {
            throw new IllegalArgumentException("Server name type cannot be less than zero");
        }
        else if (type > 255)
        {
            throw new IllegalArgumentException("Server name type cannot be greater than 255");
        }
        this.type = type;
    }

    /// Returns the server name type of this `SNIMatcher` object.
    final int getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Attempts to match the given `SNIServerName`.
    abstract bool matches(SNIServerName serverName);
}
// port:end
