/*
 * Copyright (c) 1999, 2003, Oracle and/or its affiliates. All rights reserved.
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
// KeyManager.java
// Modified by the Flint authors.

/// The Java type `javax.net.ssl.KeyManager`.
module flint.javax.net.ssl.keymanager;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.net.ssl.KeyManager sha256:53b084bce717ee0003e9d5e196a902ff0eb150cea2745e0dfa820134e3807585
/// This is the base interface for JSSE key managers. <P> KeyManagers are responsible for managing the key material
/// which is used to authenticate the local SSLSocket to its peer. If no key material is available, the socket will be
/// unable to present authentication credentials. <P> KeyManagers are created by either using a KeyManagerFactory, or by
/// implementing one of the KeyManager subclasses.
interface KeyManager
{
}
// port:end
