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
// Permission.java
// Modified by the Flint authors.

/// The Java type `java.security.Permission`.
module flint.java.security.permission;

import flint.java.security.guard : Guard;
import flint.java.security.permissioncollection : PermissionCollection;
import flint.java.lang.javaobject : JavaObject;
import flint.engine.aot.any : Any;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.Permission sha256:fb32fdc15e417f4eded070dcbf3b41436aee2d3f02c70ec413f40eb00bc4de44
/// Abstract class for representing access to a system resource. All permissions have a name (whose interpretation
/// depends on the subclass), as well as abstract functions for defining the semantics of the particular Permission
/// subclass. Most `Permission` objects also include an "actions" list that tells the actions that are permitted for the
/// object. For example, for a `java.io.FilePermission` object, the permission name is the pathname of a file (or
/// directory), and the actions list (such as "read, write") specifies which actions are granted for the specified file
/// (or for files in the specified directory). The actions list is optional for `Permission` objects, such as
/// `java.lang.RuntimePermission`, that don't need such a list; you either have the named permission (such as
/// "system.exit") or you don't. An important method that must be implemented by each subclass is the `implies` method
/// to compare Permissions. Basically, "permission p1 implies permission p2" means that if one is granted permission p1,
/// one is naturally granted permission p2. Thus, this is not an equality test, but rather more of a subset test. <P>
/// `Permission` objects are similar to `String` objects in that they are immutable once they have been created.
/// Subclasses should not provide methods that can change the state of a permission once it has been created.
abstract class Permission : Guard
{
    mixin JavaObject;

    private string name;

    /// Constructs a permission with the specified name.
    this(string name)
    {
        this.name = name;
    }

    /// Implements the guard interface for a permission. The `SecurityManager.checkPermission` method is called, passing
    /// this permission object as the permission to check. Returns silently if access is granted. Otherwise, throws a
    /// `SecurityException`.
    void checkGuard(Any object)
    {
        // port:body java.security.Permission#checkGuard(Object)
        // Java asks the installed SecurityManager to check this permission; the SecurityManager is excluded by scope
        // (jdk-port.md), so there is never one and access is always allowed.
        // port:end-body
    }

    /// Checks if the specified permission's actions are "implied by" this object's actions. <P> This must be
    /// implemented by subclasses of `Permission`, as they are the only ones that can impose semantics on a `Permission`
    /// object. The `implies` method is used by the AccessController to determine whether a requested permission is
    /// implied by another permission that is known to be valid in the current execution context.
    abstract bool implies(Permission permission);

    /// Checks two `Permission` objects for equality. <P> Do not use the `equals` method for making access control
    /// decisions; use the `implies` method.
    abstract bool equals(Object other);

    /// Returns the hash code value for this `Permission` object. <P> The required `hashCode` behavior for `Permission`
    /// Objects is the following: Whenever it is invoked on the same `Permission` object more than once during an
    /// execution of a Java application, the `hashCode` method must consistently return the same integer. This integer
    /// need not remain consistent from one execution of an application to another execution of the same application. If
    /// two `Permission` objects are equal according to the `equals` method, then calling the `hashCode` method on each
    /// of the two `Permission` objects must produce the same integer result.
    abstract int hashCode();

    /// Returns the name of this `Permission`. For example, in the case of a `java.io.FilePermission`, the name will be
    /// a pathname.
    final string getName() const pure nothrow @nogc
    {
        return this.name;
    }

    /// Returns the actions as a `String`. This is abstract so subclasses can defer creating a `String` representation
    /// until one is needed. Subclasses should always return actions in what they consider to be their canonical form.
    /// For example, two FilePermission objects created via the following: perm1 = new FilePermission(p1,"read,write");
    /// perm2 = new FilePermission(p2,"write,read"); both return "read,write" when the `getActions` method is invoked.
    abstract string getActions();

    /// Returns an empty `PermissionCollection` for a given `Permission` object, or `null` if one is not defined.
    /// Subclasses of class `Permission` should override this if they need to store their permissions in a particular
    /// `PermissionCollection` object in order to provide the correct semantics when the `PermissionCollection.implies`
    /// method is called. If `null` is returned, then the caller of this method is free to store permissions of this
    /// type in any `PermissionCollection` they choose (one that uses a Hashtable, one that uses a Vector, etc.).
    PermissionCollection newPermissionCollection()
    {
        // port:translated java.security.Permission#newPermissionCollection(): B1 B2
        return null;
    }

    /// Returns a string describing this `Permission`. The convention is to specify the class name, the permission name,
    /// and the actions in the following format: '("ClassName" "name" "actions")', or '("ClassName" "name")' if actions
    /// list is `null` or empty.
    override string toString()
    {
        // port:body java.security.Permission#toString()
        assert(0, "port:body java.security.Permission#toString()");
        // port:end-body
    }
}
// port:end
