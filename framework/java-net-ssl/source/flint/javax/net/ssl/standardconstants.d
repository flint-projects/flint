/*
 * Copyright (c) 2012, Oracle and/or its affiliates. All rights reserved.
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
// StandardConstants.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.StandardConstants`.
module flint.javax.net.ssl.standardconstants;

import flint.java.lang.error : AssertionError;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.StandardConstants sha256:189ad1e54bffa71d4bf6fa3395466a1bc6146b57e09016fc1ccd40a9c4b7d6a9
/// Standard constants definitions
final class StandardConstants
{
    private this()
    {
        // port:body javax.net.ssl.StandardConstants#<init>()
        assert(0, "port:body javax.net.ssl.StandardConstants#<init>()");
        // port:end-body
    }

    // port:pending javax.net.ssl.StandardConstants#SNI_HOST_NAME: a constant whose initializer is not a literal
}
// port:end
