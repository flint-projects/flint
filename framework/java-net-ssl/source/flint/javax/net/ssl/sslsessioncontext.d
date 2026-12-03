/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// SSLSessionContext.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLSessionContext`.
module flint.javax.net.ssl.sslsessioncontext;

import flint.javax.net.ssl.sslsession : SSLSession;
import flint.java.util.enumeration : Enumeration;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLSessionContext sha256:8a992aa591dcd8f8f608798198b64928765e6cfb469d5cdd243de3c2299ee0f3
/// A SSLSessionContext represents a set of SSLSessions associated with a single entity. For example, it could be
/// associated with a server or client who participates in many sessions concurrently. Not all environments will contain
/// session contexts. For example, stateless session resumption. Session contexts may not contain all sessions. For
/// example, stateless sessions are not stored in the session context. There are SSLSessionContext parameters that
/// affect how sessions are stored: <UL> <LI>Sessions can be set to expire after a specified time limit. <LI>The number
/// of sessions that can be stored in context can be limited. </UL> A session can be retrieved based on its session id,
/// and all session id's in a SSLSessionContext can be listed.
interface SSLSessionContext
{
    /// Returns the SSLSession bound to the specified session id.
    SSLSession getSession(byte[] sessionId);

    /// Returns an Enumeration of all known session id's grouped under this SSLSessionContext. Session contexts may not
    /// contain all sessions. For example, stateless sessions are not stored in the session context.
    Enumeration!(byte[]) getIds();

    /// Sets the timeout limit for SSLSession objects grouped under this SSLSessionContext. If the timeout limit is set
    /// to 't' seconds, a session exceeds the timeout limit 't' seconds after its creation time. When the timeout limit
    /// is exceeded for a session, the SSLSession object is invalidated and future connections cannot resume or rejoin
    /// the session. A check for sessions exceeding the timeout is made immediately whenever the timeout limit is
    /// changed for this SSLSessionContext.
    void setSessionTimeout(int seconds);

    /// Returns the timeout limit of SSLSession objects grouped under this SSLSessionContext. If the timeout limit is
    /// set to 't' seconds, a session exceeds the timeout limit 't' seconds after its creation time. When the timeout
    /// limit is exceeded for a session, the SSLSession object is invalidated and future connections cannot resume or
    /// rejoin the session. A check for sessions exceeding the timeout limit is made immediately whenever the timeout
    /// limit is changed for this SSLSessionContext.
    int getSessionTimeout();

    /// Sets the size of the cache used for storing SSLSession objects grouped under this SSLSessionContext.
    void setSessionCacheSize(int size);

    /// Returns the size of the cache used for storing SSLSession objects grouped under this SSLSessionContext.
    int getSessionCacheSize();
}
// port:end
