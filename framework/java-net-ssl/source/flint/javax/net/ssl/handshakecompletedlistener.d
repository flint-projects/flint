/*
 * Copyright (c) 1997, 2001, Oracle and/or its affiliates. All rights reserved.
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
// HandshakeCompletedListener.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.HandshakeCompletedListener`.
module flint.javax.net.ssl.handshakecompletedlistener;

import flint.java.util.eventlistener : EventListener;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.HandshakeCompletedListener sha256:960f0a2e580592024073134ebd4fa5e07bd8510ae3412979efd7d751f37b1192
/// This interface is implemented by any class which wants to receive notifications about the completion of an SSL
/// protocol handshake on a given SSL connection. <P> When an SSL handshake completes, new security parameters will have
/// been established. Those parameters always include the security keys used to protect messages. They may also include
/// parameters associated with a new session such as authenticated peer identity and a new SSL cipher suite.
interface HandshakeCompletedListener : EventListener
{
    // port:pending javax.net.ssl.HandshakeCompletedListener#handshakeCompleted(HandshakeCompletedEvent): type javax.net.ssl.HandshakeCompletedEvent is not mapped to a D symbol
}
// port:end
