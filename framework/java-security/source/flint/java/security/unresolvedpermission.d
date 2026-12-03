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
// UnresolvedPermission.java
// Modified by the Flint authors.

/// The Java type `java.security.UnresolvedPermission`.
module flint.java.security.unresolvedpermission;

import flint.java.security.cert.certificate : Certificate;
import flint.java.security.permission : Permission;
import flint.java.security.permissioncollection : PermissionCollection;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.UnresolvedPermission sha256:7357d9eaf799eb1458fc3178a222baf5fc737bc7062b5261da78c772c929ca38
/// The `UnresolvedPermission` class is used to hold Permissions that were "unresolved" when the Policy was initialized.
/// An unresolved permission is one whose actual Permission class does not yet exist at the time the Policy is
/// initialized (see below). The policy for a Java runtime (specifying which permissions are available for code from
/// various principals) is represented by a Policy object. Whenever a Policy is initialized or refreshed, Permission
/// objects of appropriate classes are created for all permissions allowed by the Policy. Many permission class types
/// referenced by the policy configuration are ones that exist locally (i.e., ones that can be found on CLASSPATH).
/// Objects for such permissions can be instantiated during Policy initialization. For example, it is always possible to
/// instantiate a java.io.FilePermission, since the FilePermission class is found on the CLASSPATH. Other permission
/// classes may not yet exist during Policy initialization. For example, a referenced permission class may be in a JAR
/// file that will later be loaded. For each such class, an `UnresolvedPermission` is instantiated. Thus, an
/// `UnresolvedPermission` is essentially a "placeholder" containing information about the permission. Later, when code
/// calls `AccessController.checkPermission` on a permission of a type that was previously unresolved, but whose class
/// has since been loaded, previously-unresolved permissions of that type are "resolved". That is, for each such
/// `UnresolvedPermission`, a new object of the appropriate class type is instantiated, based on the information in the
/// `UnresolvedPermission`. To instantiate the new class, `UnresolvedPermission` assumes the class provides a zero, one,
/// and/or two-argument constructor. The zero-argument constructor would be used to instantiate a permission without a
/// name and without actions. A one-arg constructor is assumed to take a `String` name as input, and a two-arg
/// constructor is assumed to take a `String` name and `String` actions as input. `UnresolvedPermission` may invoke a
/// constructor with a `null` name and/or actions. If an appropriate permission constructor is not available, the
/// `UnresolvedPermission` is ignored and the relevant permission will not be granted to executing code. The newly
/// created permission object replaces the `UnresolvedPermission`, which is removed. Note that the `getName` method for
/// an `UnresolvedPermission` returns the `type` (class name) for the underlying permission that has not been resolved.
final class UnresolvedPermission : Permission
{
    mixin JavaObject;

    private string type;
    private string name;
    private string actions;
    private Certificate[] certs;

    /// Creates a new `UnresolvedPermission` containing the permission information needed later to actually create a
    /// Permission of the specified class, when the permission is resolved.
    this(string type, string name, string actions, Certificate[] certs)
    {
        // port:body java.security.UnresolvedPermission#<init>(String,String,String,java.security.cert.Certificate[])
        import flint.java.lang.nullpointerexception : NullPointerException;

        super(type);
        if (type is null)
            throw new NullPointerException("type can't be null");
        this.type = type;
        this.name = name;
        this.actions = actions;
        // Java keeps only the signer certificates of X.509 chains; Flint has no X509Certificate, so no certificate is
        // one and, as Java does for such an array, the whole (copied) array is kept.
        if (certs !is null)
        {
            this.certs = new Certificate[certs.length];
            this.certs[] = certs[];
        }
        // port:end-body
    }

    /// try and resolve this permission using the class loader of the permission that was passed in.
    package Permission resolve(Permission p, Certificate[] certs)
    {
        // port:body java.security.UnresolvedPermission#resolve(Permission,java.security.cert.Certificate[])
        import flint.engine.aot.objects : objectEquals;

        if (this.certs !is null)
        {
            if (certs is null)
                return null;
            // Every certificate this permission was signed with must be among the given ones.
            foreach (mine; this.certs)
            {
                bool match;
                foreach (theirs; certs)
                    if (objectEquals(mine, theirs))
                    {
                        match = true;
                        break;
                    }
                if (!match)
                    return null;
            }
        }
        // Java then builds the resolved permission reflectively, through the (), (String) or (String, String) constructor of
        // p's class. Flint constructs no class reflectively (AGENTS.md), which is Java's outcome when that constructor is
        // missing: null.
        return null;
        // port:end-body
    }

    /// This method always returns `false` for unresolved permissions. That is, an `UnresolvedPermission` is never
    /// considered to imply another permission.
    override bool implies(Permission p) pure nothrow @nogc
    {
        // port:translated java.security.UnresolvedPermission#implies(Permission): B1 B2
        return false;
    }

    /// Checks two `UnresolvedPermission` objects for equality. Checks that `obj` is an `UnresolvedPermission`, and has
    /// the same type (class) name, permission name, actions, and certificates as this object. To determine certificate
    /// equality, this method only compares actual signer certificates. Supporting certificate chains are not taken into
    /// consideration by this method.
    override bool equals(Object other)
    {
        // port:body java.security.UnresolvedPermission#equals(Object)
        import flint.engine.aot.objects : objectEquals;

        static bool covers(Certificate[] left, Certificate[] right)
        {
            foreach (l; left)
            {
                bool match;
                foreach (r; right)
                    if (objectEquals(l, r))
                    {
                        match = true;
                        break;
                    }
                if (!match)
                    return false;
            }
            return true;
        }

        if (other is this)
            return true;
        auto that = cast(UnresolvedPermission) other;
        // R26: a null name or actions string is empty, so the strings compare by value.
        if (that is null || type != that.type || name != that.name || actions != that.actions)
            return false;
        if ((certs is null) != (that.certs is null) || (certs !is null && certs.length != that.certs.length))
            return false;
        return covers(certs, that.certs) && covers(that.certs, certs);
        // port:end-body
    }

    /// Returns the hash code value for this object.
    override int hashCode()
    {
        // port:body java.security.UnresolvedPermission#hashCode()
        import flint.java.lang.string : stringHashCode;

        // R26: a null name or actions string is empty, whose hash (0) leaves the XOR unchanged, as Java's null check does.
        return stringHashCode(type) ^ stringHashCode(name) ^ stringHashCode(actions);
        // port:end-body
    }

    /// Returns the canonical string representation of the actions, which currently is the empty string "", since there
    /// are no actions for an `UnresolvedPermission`. That is, the actions for the permission that will be created when
    /// this `UnresolvedPermission` is resolved may be non-null, but an `UnresolvedPermission` itself is never
    /// considered to have any actions.
    override string getActions() pure nothrow @nogc
    {
        // port:translated java.security.UnresolvedPermission#getActions(): B1 B2
        return "";
    }

    /// Get the type (class name) of the underlying permission that has not been resolved.
    string getUnresolvedType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Get the target name of the underlying permission that has not been resolved.
    string getUnresolvedName() const pure nothrow @nogc
    {
        return this.name;
    }

    /// Get the actions for the underlying permission that has not been resolved.
    string getUnresolvedActions() const pure nothrow @nogc
    {
        return this.actions;
    }

    /// Get the signer certificates (without any supporting chain) for the underlying permission that has not been
    /// resolved.
    Certificate[] getUnresolvedCerts()
    {
        // port:body java.security.UnresolvedPermission#getUnresolvedCerts()
        if (certs is null)
            return null;
        auto copy = new Certificate[certs.length];
        copy[] = certs[];
        return copy;
        // port:end-body
    }

    /// Returns a string describing this `UnresolvedPermission`. The convention is to specify the class name, the
    /// permission name, and the actions, in the following format: '(unresolved "ClassName" "name" "actions")'.
    override string toString() pure nothrow
    {
        // port:translated java.security.UnresolvedPermission#toString(): B1 B2 B3 B19
        return ((((("(unresolved " ~ type) ~ " ") ~ name) ~ " ") ~ actions) ~ ")";
    }

    /// Returns a new PermissionCollection object for storing `UnresolvedPermission` objects.
    override PermissionCollection newPermissionCollection()
    {
        // port:body java.security.UnresolvedPermission#newPermissionCollection()
        // Java returns a package-private UnresolvedPermissionCollection, which Flint has not ported; null is Permission's
        // default ("no specific collection"), so callers keep these permissions in a general collection.
        return null;
        // port:end-body
    }

    // port:pending java.security.UnresolvedPermission#PARAMS0: a constant whose initializer is not a literal

    // port:pending java.security.UnresolvedPermission#PARAMS1: a constant whose initializer is not a literal

    // port:pending java.security.UnresolvedPermission#PARAMS2: a constant whose initializer is not a literal

    // port:pending java.security.UnresolvedPermission#debug: a constant whose initializer is not a literal

    // port:pending java.security.UnresolvedPermission#readObject(java.io.ObjectInputStream): type java.io.ObjectInputStream is excluded (jvm-platform)

    // port:pending java.security.UnresolvedPermission#writeObject(java.io.ObjectOutputStream): type java.io.ObjectOutputStream is excluded (jvm-platform)
}

@("port:oracle java.security.UnresolvedPermission#getActions()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, UnresolvedPermission)];
    storage[] = __traits(initSymbol, UnresolvedPermission)[];
    auto self = cast(UnresolvedPermission) storage.ptr; // no constructor: the body never reads it
    assert(self.UnresolvedPermission.getActions() == "");
}

@("port:oracle java.security.UnresolvedPermission#implies(Permission)")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, UnresolvedPermission)];
    storage[] = __traits(initSymbol, UnresolvedPermission)[];
    auto self = cast(UnresolvedPermission) storage.ptr; // no constructor: the body never reads it
    assert(!self.UnresolvedPermission.implies(cast(Permission) null));
}
// port:end
