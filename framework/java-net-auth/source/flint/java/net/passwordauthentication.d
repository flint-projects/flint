/*
 * Copyright (c) 1997, 2013, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/net/
// PasswordAuthentication.java
// Modified by the Flint authors.

/// The Java type `java.net.PasswordAuthentication`.
module flint.java.net.passwordauthentication;

import flint.java.lang.object : Object_;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.net.PasswordAuthentication sha256:75e12b9cf3331d52ec513a8023fae51679615250c38bc35e858f3f6d914a6d29
/// The class PasswordAuthentication is a data holder that is used by Authenticator. It is simply a repository for a
/// user name and a password.
final class PasswordAuthentication : Object_
{
    private string userName;
    private wchar[] password;

    /// Creates a new `PasswordAuthentication` object from the given user name and password. Note that the given user
    /// password is cloned before it is stored in the new `PasswordAuthentication` object.
    this(string userName, wchar[] password) pure nothrow
    {
        // port:translated java.net.PasswordAuthentication#<init>(String,char[]): B3 B9 B12 B31
        this.userName = userName;
        this.password = password.dup;
    }

    /// Returns the user name.
    string getUserName() pure nothrow @nogc
    {
        // port:translated java.net.PasswordAuthentication#getUserName(): B1 B3
        return userName;
    }

    /// Returns the user password. Note that this method returns a reference to the password. It is the caller's
    /// responsibility to zero out the password information after it is no longer needed.
    wchar[] getPassword() pure nothrow @nogc
    {
        // port:translated java.net.PasswordAuthentication#getPassword(): B1 B3
        return password;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.net.PasswordAuthentication#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.net.PasswordAuthentication"; // Java's getClass().getName()
    }
}
// port:end
