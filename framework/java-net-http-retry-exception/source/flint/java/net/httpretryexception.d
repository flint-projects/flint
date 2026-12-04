/*
 * Copyright (c) 2004, 2019, Oracle and/or its affiliates. All rights reserved.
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
// HttpRetryException.java
// Modified by the Flint authors.

/// The Java type `java.net.HttpRetryException`.
module flint.java.net.httpretryexception;

import flint.java.io.ioexception : IOException;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.net.HttpRetryException sha256:52e9e4b7c6f2f1704c94f1241be57f7445153428dfd2562ceac3bdd4d2da4782
/// Thrown to indicate that a HTTP request needs to be retried but cannot be retried automatically, due to streaming
/// mode being enabled.
class HttpRetryException : IOException
{
    /// The response code.
    private int responseCode_;
    /// The URL to be redirected to.
    private string location;

    /// Constructs a new `HttpRetryException` from the specified response code and exception detail message
    this(string detail, int code) pure nothrow @nogc
    {
        // port:translated java.net.HttpRetryException#<init>(String,int): B3 B9 B23
        super(detail, __FILE__, __LINE__);
        responseCode_ = code;
    }

    /// Constructs a new `HttpRetryException` with detail message responseCode and the contents of the Location response
    /// header field.
    this(string detail, int code, string location, string file = __FILE__, size_t line = __LINE__) pure nothrow @nogc
    {
        // port:translated java.net.HttpRetryException#<init>(String,int,String): B3 B9 B23
        super(detail, file, line);
        responseCode_ = code;
        this.location = location;
    }

    /// Returns the http response code
    int responseCode()
    {
        // port:translated java.net.HttpRetryException#responseCode(): B1 B3
        return responseCode_;
    }

    /// Returns a string explaining why the http request could not be retried.
    string getReason()
    {
        // port:translated java.net.HttpRetryException#getReason(): B1 B34
        return this.msg;
    }

    /// Returns the value of the Location header field if the error resulted from redirection.
    string getLocation()
    {
        // port:translated java.net.HttpRetryException#getLocation(): B1 B3
        return location;
    }

    override string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.net.HttpRetryException#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.net.HttpRetryException"; // Java's getClass().getName()
    }
}
// port:end
