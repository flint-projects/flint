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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// GuardedObject.java
// Modified by the Flint authors.

/// The Java type `java.security.GuardedObject`.
module flint.java.security.guardedobject;

import flint.java.security.guard : Guard;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.GuardedObject sha256:958e62617e0da4e8e34fccf29b5787eaa8930526ec7c280146233e462582ff5e
/// A GuardedObject is an object that is used to protect access to another object. A GuardedObject encapsulates a target
/// object and a Guard object, such that access to the target object is possible only if the Guard object allows it.
/// Once an object is encapsulated by a GuardedObject, access to that object is controlled by the `getObject` method,
/// which invokes the `checkGuard` method on the Guard object that is guarding access. If access is not allowed, an
/// exception is thrown.
class GuardedObject
{
    private Any object;
    private Guard guard;

    /// Constructs a GuardedObject using the specified object and guard. If the Guard object is `null`, then no
    /// restrictions will be placed on who can access the object.
    this(Any object, Guard guard)
    {
        this.guard = guard;
        this.object = object;
    }

    /// Retrieves the guarded object, or throws an exception if access to the guarded object is denied by the guard.
    Any getObject()
    {
        // port:body java.security.GuardedObject#getObject()
        assert(0, "port:body java.security.GuardedObject#getObject()");
        // port:end-body
    }

    // port:pending java.security.GuardedObject#writeObject(java.io.ObjectOutputStream): type java.io.ObjectOutputStream is excluded (jvm-platform)
}
// port:end
