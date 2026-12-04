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
// PermissionCollection.java
// Modified by the Flint authors.

/// The Java type `java.security.PermissionCollection`.
module flint.java.security.permissioncollection;

import flint.java.util.enumeration : Enumeration;
import flint.java.security.permission : Permission;
import flint.conc.word : ProcessWord;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.PermissionCollection sha256:0ea86ca0196b3da5cddb6d7427de2eefe6b55e549e895f0dd14b9ec873c80022
/// Abstract class representing a collection of Permission objects. With a `PermissionCollection`, you can: <UL> <LI>
/// add a permission to the collection using the `add` method. <LI> check to see if a particular permission is implied
/// in the collection, using the `implies` method. <LI> enumerate all the permissions, using the `elements` method.
/// </UL> When it is desirable to group together a number of `Permission` objects of the same type, the
/// `newPermissionCollection` method on that particular type of `Permission` object should first be called. The default
/// behavior (from the `Permission` class) is to simply return `null`. Subclasses of class `Permission` override the
/// method if they need to store their permissions in a particular `PermissionCollection` object in order to provide the
/// correct semantics when the `PermissionCollection.implies` method is called. If a non-null value is returned, that
/// `PermissionCollection` must be used. If `null` is returned, then the caller of `newPermissionCollection` is free to
/// store permissions of the given type in any `PermissionCollection` they choose (one that uses a `Hashtable`, one that
/// uses a `Vector`, etc.). The collection returned by the `Permission.newPermissionCollection` method is a homogeneous
/// collection, which stores only `Permission` objects for a given permission type. A `PermissionCollection` may also be
/// heterogeneous. For example, `Permissions` is a `PermissionCollection` subclass that represents a collection of
/// `PermissionCollection` objects. That is, its members are each a homogeneous `PermissionCollection`. For example, a
/// `Permission` object might have a `FilePermissionCollection` for all the `FilePermission` objects, a
/// `SocketPermissionCollection` for all the `SocketPermission` objects, and so on. Its `add` method adds a permission
/// to the appropriate collection. Whenever a permission is added to a heterogeneous `PermissionCollection` such as
/// `Permissions`, and the `PermissionCollection` doesn't yet contain a `PermissionCollection` of the specified
/// permission's type, the `PermissionCollection` should call the `newPermissionCollection` method on the permission's
/// class to see if it requires a special `PermissionCollection`. If `newPermissionCollection` returns `null`, the
/// `PermissionCollection` is free to store the permission in any type of `PermissionCollection` it desires (one using a
/// `Hashtable`, one using a `Vector`, etc.). For example, the `Permissions` object uses a default
/// `PermissionCollection` implementation that stores the permission objects in a `Hashtable`. Subclass implementations
/// of `PermissionCollection` should assume that they may be called simultaneously from multiple threads, and therefore
/// should be synchronized properly. Furthermore, Enumerations returned via the `elements` method are not fail-fast.
/// Modifications to a collection should not be performed while enumerating over that collection.
abstract class PermissionCollection
{
    private shared ProcessWord readOnly;

    /// Adds a permission object to the current collection of permission objects.
    abstract void add(Permission permission);

    /// Checks to see if the specified permission is implied by the collection of `Permission` objects held in this
    /// `PermissionCollection`.
    abstract bool implies(Permission permission);

    /// Returns an enumeration of all the Permission objects in the collection.
    abstract Enumeration!Permission elements();

    /// Marks this `PermissionCollection` object as "readonly". After a `PermissionCollection` object is marked as
    /// readonly, no new `Permission` objects can be added to it using `add`.
    void setReadOnly()
    {
        // port:translated java.security.PermissionCollection#setReadOnly(): B2 B9 B46
        readOnly.set(true);
    }

    /// Returns `true` if this `PermissionCollection` object is marked as readonly. If it is readonly, no new
    /// `Permission` objects can be added to it using `add`. By default, the object is not readonly. It can be set to
    /// readonly by a call to `setReadOnly`.
    bool isReadOnly()
    {
        // port:translated java.security.PermissionCollection#isReadOnly(): B1 B3 B46
        return readOnly.get() != 0;
    }

    // port:pending java.security.PermissionCollection#elementsAsStream(): type java.util.stream.Stream is not mapped to a D symbol

    // port:pending java.security.PermissionCollection#toString(): the body is not written yet (--strip-pending)
}

@("port:oracle java.security.PermissionCollection#isReadOnly()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, PermissionCollection)];
    storage[] = __traits(initSymbol, PermissionCollection)[];
    auto self = cast(PermissionCollection) storage.ptr; // no constructor: the body never reads it
    assert(!self.PermissionCollection.isReadOnly());
}

@("port:oracle java.security.PermissionCollection#setReadOnly()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, PermissionCollection)];
    storage[] = __traits(initSymbol, PermissionCollection)[];
    auto self = cast(PermissionCollection) storage.ptr; // no constructor: the body never reads it
    self.PermissionCollection.setReadOnly();
}
// port:end
