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
// SSLSessionBindingListener.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.SSLSessionBindingListener`.
module flint.javax.net.ssl.sslsessionbindinglistener;

import flint.java.util.eventlistener : EventListener;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.SSLSessionBindingListener sha256:063e7aaeb206023c68ca6e426bfcb6cee537c5a441ce3f71c3aa4fba8d4ce361
/// This interface is implemented by objects which want to know when they are being bound or unbound from a SSLSession.
/// When either event occurs via `Object)` or `SSLSession.removeValue(String)`, the event is communicated through a
/// SSLSessionBindingEvent identifying the session.
interface SSLSessionBindingListener : EventListener
{
    // port:pending javax.net.ssl.SSLSessionBindingListener#valueBound(SSLSessionBindingEvent): type javax.net.ssl.SSLSessionBindingEvent is not mapped to a D symbol

    // port:pending javax.net.ssl.SSLSessionBindingListener#valueUnbound(SSLSessionBindingEvent): type javax.net.ssl.SSLSessionBindingEvent is not mapped to a D symbol
}
// port:end
