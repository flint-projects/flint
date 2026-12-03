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

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.UnresolvedPermission sha256:dd046b56818a9c393560875fc3380cd94623a2b61cee9b3babc8ef653bf7bf70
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

@("port:oracle java.security.UnresolvedPermission#<init>(String,String,String,java.security.cert.Certificate[])")
unittest
{
    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 55 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto made = new UnresolvedPermission("a", "a", "a", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "a");
        assert(made.getUnresolvedName() == "a");
        assert(made.getUnresolvedActions() == "a");
        assert(made.toString() == "(unresolved a a a)");
    }
    {
        auto made = new UnresolvedPermission("ABC", "ABC", "ABC", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "ABC");
        assert(made.getUnresolvedName() == "ABC");
        assert(made.getUnresolvedActions() == "ABC");
        assert(made.toString() == "(unresolved ABC ABC ABC)");
    }
    {
        auto made = new UnresolvedPermission("rwx", "rwx", "rwx", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "rwx");
        assert(made.getUnresolvedName() == "rwx");
        assert(made.getUnresolvedActions() == "rwx");
        assert(made.toString() == "(unresolved rwx rwx rwx)");
    }
    {
        auto made = new UnresolvedPermission("0", "0", "0", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "0");
        assert(made.getUnresolvedName() == "0");
        assert(made.getUnresolvedActions() == "0");
        assert(made.toString() == "(unresolved 0 0 0)");
    }
    {
        auto made = new UnresolvedPermission("-1", "-1", "-1", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "-1");
        assert(made.getUnresolvedName() == "-1");
        assert(made.getUnresolvedActions() == "-1");
        assert(made.toString() == "(unresolved -1 -1 -1)");
    }
    {
        auto made = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\u00E9t\u00E9");
        assert(made.getUnresolvedName() == "\u00E9t\u00E9");
        assert(made.getUnresolvedActions() == "\u00E9t\u00E9");
        assert(made.toString() == "(unresolved \u00E9t\u00E9 \u00E9t\u00E9 \u00E9t\u00E9)");
    }
    {
        auto made = new UnresolvedPermission("\u00E9t\u00E9", "\U0001F600", "rw-r--r--", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\u00E9t\u00E9");
        assert(made.getUnresolvedName() == "\U0001F600");
        assert(made.getUnresolvedActions() == "rw-r--r--");
        assert(made.toString() == "(unresolved \u00E9t\u00E9 \U0001F600 rw-r--r--)");
    }
    {
        auto made = new UnresolvedPermission("ABC", "abc", "rw-r--r--", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "ABC");
        assert(made.getUnresolvedName() == "abc");
        assert(made.getUnresolvedActions() == "rw-r--r--");
        assert(made.toString() == "(unresolved ABC abc rw-r--r--)");
    }
    {
        auto made = new UnresolvedPermission("123", "\u00E9t\u00E9", "123", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "123");
        assert(made.getUnresolvedName() == "\u00E9t\u00E9");
        assert(made.getUnresolvedActions() == "123");
        assert(made.toString() == "(unresolved 123 \u00E9t\u00E9 123)");
    }
    {
        auto made = new UnresolvedPermission("rw-r--r--", "0", "a-b", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "rw-r--r--");
        assert(made.getUnresolvedName() == "0");
        assert(made.getUnresolvedActions() == "a-b");
        assert(made.toString() == "(unresolved rw-r--r-- 0 a-b)");
    }
    {
        auto made = new UnresolvedPermission("", "abc", "rwx", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "");
        assert(made.getUnresolvedName() == "abc");
        assert(made.getUnresolvedActions() == "rwx");
        assert(made.toString() == "(unresolved  abc rwx)");
    }
    {
        auto made = new UnresolvedPermission("123", "123", "rwx", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "123");
        assert(made.getUnresolvedName() == "123");
        assert(made.getUnresolvedActions() == "rwx");
        assert(made.toString() == "(unresolved 123 123 rwx)");
    }
    {
        auto made = new UnresolvedPermission("abc", "\u00E9t\u00E9", "rw-r--r--", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "abc");
        assert(made.getUnresolvedName() == "\u00E9t\u00E9");
        assert(made.getUnresolvedActions() == "rw-r--r--");
        assert(made.toString() == "(unresolved abc \u00E9t\u00E9 rw-r--r--)");
    }
    {
        auto made = new UnresolvedPermission(" ", "abc", "-1", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == " ");
        assert(made.getUnresolvedName() == "abc");
        assert(made.getUnresolvedActions() == "-1");
        assert(made.toString() == "(unresolved   abc -1)");
    }
    {
        auto made = new UnresolvedPermission("rwx", "", "type can't be null", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "rwx");
        assert(made.getUnresolvedName() == "");
        assert(made.getUnresolvedActions() == "type can't be null");
        assert(made.toString() == "(unresolved rwx  type can't be null)");
    }
    {
        auto made = new UnresolvedPermission("type can't be null", "type can't be null",
                "\u00E9t\u00E9", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "type can't be null");
        assert(made.getUnresolvedName() == "type can't be null");
        assert(made.getUnresolvedActions() == "\u00E9t\u00E9");
        assert(made.toString() == "(unresolved type can't be null type can't be null \u00E9t\u00E9)");
    }
    {
        auto made = new UnresolvedPermission("123", "0", "", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "123");
        assert(made.getUnresolvedName() == "0");
        assert(made.getUnresolvedActions() == "");
        assert(made.toString() == "(unresolved 123 0 )");
    }
    {
        auto made = new UnresolvedPermission("\u00E9t\u00E9", "a", "123", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\u00E9t\u00E9");
        assert(made.getUnresolvedName() == "a");
        assert(made.getUnresolvedActions() == "123");
        assert(made.toString() == "(unresolved \u00E9t\u00E9 a 123)");
    }
    {
        auto made = new UnresolvedPermission("ABC", "rw-r--r--", "a", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "ABC");
        assert(made.getUnresolvedName() == "rw-r--r--");
        assert(made.getUnresolvedActions() == "a");
        assert(made.toString() == "(unresolved ABC rw-r--r-- a)");
    }
    {
        auto made = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "a", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\u00E9t\u00E9");
        assert(made.getUnresolvedName() == "\u00E9t\u00E9");
        assert(made.getUnresolvedActions() == "a");
        assert(made.toString() == "(unresolved \u00E9t\u00E9 \u00E9t\u00E9 a)");
    }
    {
        auto made = new UnresolvedPermission("0", "123", "rw-r--r--", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "0");
        assert(made.getUnresolvedName() == "123");
        assert(made.getUnresolvedActions() == "rw-r--r--");
        assert(made.toString() == "(unresolved 0 123 rw-r--r--)");
    }
    {
        auto made = new UnresolvedPermission("\uFFFD", "\uFFFD", "\uFFFD", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\uFFFD");
        assert(made.getUnresolvedName() == "\uFFFD");
        assert(made.getUnresolvedActions() == "\uFFFD");
        assert(made.toString() == "(unresolved \uFFFD \uFFFD \uFFFD)");
    }
    {
        auto made = new UnresolvedPermission("\U0001F600", "\uFFFD", "\U0001F600", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "\U0001F600");
        assert(made.getUnresolvedName() == "\uFFFD");
        assert(made.getUnresolvedActions() == "\U0001F600");
        assert(made.toString() == "(unresolved \U0001F600 \uFFFD \U0001F600)");
    }
    {
        auto made = new UnresolvedPermission("abc", "\uFFFD", " ", cast(Certificate[]) null);
        assert(made.getActions() == "");
        assert(made.getUnresolvedType() == "abc");
        assert(made.getUnresolvedName() == "\uFFFD");
        assert(made.getUnresolvedActions() == " ");
        assert(made.toString() == "(unresolved abc \uFFFD  )");
    }
}

@("port:oracle java.security.UnresolvedPermission#equals(Object)")
unittest
{
    // R14: 4 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 56 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(!new UnresolvedPermission("a", "a", "a", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("ABC", "ABC", "ABC", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("rwx", "rwx", "rwx", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("0", "0", "0", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("-1", "-1", "-1", cast(Certificate[]) null).equals(null));
    {
        auto receiver = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(Certificate[]) null);
        assert(!receiver.equals(null));
    }
    assert(!new UnresolvedPermission("-1", "ABC", "a-b", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("a", "\u00E9t\u00E9", "a", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\u00E9t\u00E9", " ", "\u00E9t\u00E9", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("ABC", "", "\U0001F600", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("123", "0", "0", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\u00E9t\u00E9", "\U0001F600", "a", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\U0001F600", "-1", "123", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("a", "rw-r--r--", "123", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("123", "rwx", "123", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("", "rw-r--r--", "\U0001F600", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("rw-r--r--", " ", "ABC", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\u00E9t\u00E9", "rw-r--r--", "ABC", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission(" ", "0", "\u00E9t\u00E9", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\uFFFD", "\uFFFD", "\uFFFD", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\uFFFD", "\U0001F600", "", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("ABC", "123", "\uFFFD", cast(Certificate[]) null).equals(null));
    assert(!new UnresolvedPermission("\uFFFD", "-1", "rwx", cast(Certificate[]) null).equals(null));
}

@("port:oracle java.security.UnresolvedPermission#getActions()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, UnresolvedPermission)];
    storage[] = __traits(initSymbol, UnresolvedPermission)[];
    auto self = cast(UnresolvedPermission) storage.ptr; // no constructor: the body never reads it
    assert(self.UnresolvedPermission.getActions() == "");
}

@("port:oracle java.security.UnresolvedPermission#getUnresolvedCerts()")
unittest
{
    // R14: 5 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 30 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 55 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
}

@("port:oracle java.security.UnresolvedPermission#hashCode()")
unittest
{
    // R14: 5 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 56 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(new UnresolvedPermission("a", "a", "a", cast(Certificate[]) null).hashCode() == 97);
    assert(new UnresolvedPermission("ABC", "ABC", "ABC", cast(Certificate[]) null).hashCode() == 64_578);
    assert(new UnresolvedPermission("rwx", "rwx", "rwx", cast(Certificate[]) null).hashCode() == 113_363);
    assert(new UnresolvedPermission("0", "0", "0", cast(Certificate[]) null).hashCode() == 48);
    assert(new UnresolvedPermission("-1", "-1", "-1", cast(Certificate[]) null).hashCode() == 1444);
    {
        auto receiver = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(Certificate[]) null);
        assert(receiver.hashCode() == 227_742);
    }
    assert(new UnresolvedPermission("a", "0", "\U0001F600", cast(Certificate[]) null).hashCode() == 1_772_850);
    assert(new UnresolvedPermission("-1", "rw-r--r--", "0", cast(Certificate[]) null).hashCode() == 1_639_347_932);
    assert(new UnresolvedPermission("", "\U0001F600", "a-b", cast(Certificate[]) null).hashCode() == 1_735_829);
    {
        auto receiver = new UnresolvedPermission("\U0001F600", "", "rw-r--r--", cast(Certificate[]) null);
        assert(receiver.hashCode() == 1_638_759_979);
    }
    assert(new UnresolvedPermission("-1", "abc", "ABC", cast(Certificate[]) null).hashCode() == 98_692);
    assert(new UnresolvedPermission("rwx", "rwx", "\U0001F600", cast(Certificate[]) null).hashCode() == 1_772_899);
    assert(new UnresolvedPermission("ABC", "0", "ABC", cast(Certificate[]) null).hashCode() == 48);
    assert(new UnresolvedPermission("ABC", "rw-r--r--", " ", cast(Certificate[]) null).hashCode() == 1_639_354_154);
    {
        auto receiver = new UnresolvedPermission("\U0001F600", "rwx", "rw-r--r--", cast(Certificate[]) null);
        assert(receiver.hashCode() == 1_638_712_568);
    }
    assert(new UnresolvedPermission("\uFFFD", "\uFFFD", "\uFFFD", cast(Certificate[]) null).hashCode() == 65_533);
    assert(new UnresolvedPermission("-1", "rwx", "\uFFFD", cast(Certificate[]) null).hashCode() == 82_058);
    assert(new UnresolvedPermission("\uFFFD", " ", "ABC", cast(Certificate[]) null).hashCode() == 927);
    assert(new UnresolvedPermission("\uFFFD", "a", "a", cast(Certificate[]) null).hashCode() == 65_533);
    assert(new UnresolvedPermission("", "ABC", "\uFFFD", cast(Certificate[]) null).hashCode() == 959);
}

@("port:oracle java.security.UnresolvedPermission#implies(Permission)")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, UnresolvedPermission)];
    storage[] = __traits(initSymbol, UnresolvedPermission)[];
    auto self = cast(UnresolvedPermission) storage.ptr; // no constructor: the body never reads it
    assert(!self.UnresolvedPermission.implies(cast(Permission) null));
}

@("port:oracle java.security.UnresolvedPermission#resolve(Permission,java.security.cert.Certificate[])")
unittest
{
    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 94 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto receiver = new UnresolvedPermission("a", "a", "a", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("ABC", "ABC", "ABC", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("rwx", "rwx", "rwx", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("0", "0", "0", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("-1", "-1", "-1", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("unable to instantiate ",
                "unable to instantiate ", "unable to instantiate ", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("proper constructor for ", "abc",
                "proper constructor for ", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("rwx", "0", "-1", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("", "rw-r--r--", "", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("rwx", "rwx", "\U0001F600", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("\uFFFD", "\uFFFD", "\uFFFD", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("\uFFFD", "a-b", "rwx", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
    {
        auto receiver = new UnresolvedPermission("\uFFFD", "rwx", "unable to instantiate ", cast(Certificate[]) null);
        assert(receiver.resolve(cast(Permission) null, cast(Certificate[]) null) is null);
    }
}

@("port:oracle java.security.UnresolvedPermission#toString()")
unittest
{
    // R14: 5 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 57 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    assert(new UnresolvedPermission("a", "a", "a", cast(Certificate[]) null).toString() == "(unresolved a a a)");
    {
        auto receiver = new UnresolvedPermission("ABC", "ABC", "ABC", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved ABC ABC ABC)");
    }
    {
        auto receiver = new UnresolvedPermission("rwx", "rwx", "rwx", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved rwx rwx rwx)");
    }
    assert(new UnresolvedPermission("0", "0", "0", cast(Certificate[]) null).toString() == "(unresolved 0 0 0)");
    assert(new UnresolvedPermission("-1", "-1", "-1", cast(Certificate[]) null).toString() == "(unresolved -1 -1 -1)");
    {
        auto receiver = new UnresolvedPermission("\u00E9t\u00E9", "\u00E9t\u00E9", "\u00E9t\u00E9",
                cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved \u00E9t\u00E9 \u00E9t\u00E9 \u00E9t\u00E9)");
    }
    assert(new UnresolvedPermission(")", ")", ")", cast(Certificate[]) null).toString() == "(unresolved ) ) ))");
    assert(new UnresolvedPermission("0", "123", "0", cast(Certificate[]) null).toString() == "(unresolved 0 123 0)");
    {
        auto receiver = new UnresolvedPermission("-1", "a-b", "ABC", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved -1 a-b ABC)");
    }
    {
        auto receiver = new UnresolvedPermission("-1", "rwx", "(unresolved ", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved -1 rwx (unresolved )");
    }
    {
        auto receiver = new UnresolvedPermission("\U0001F600", " ", "(unresolved ", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved \U0001F600   (unresolved )");
    }
    {
        auto receiver = new UnresolvedPermission("rw-r--r--", "", " ", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved rw-r--r--   )");
    }
    {
        auto receiver = new UnresolvedPermission("-1", "(unresolved ", "-1", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved -1 (unresolved  -1)");
    }
    {
        auto receiver = new UnresolvedPermission("abc", "ABC", " ", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved abc ABC  )");
    }
    {
        auto receiver = new UnresolvedPermission("\U0001F600", "a-b", "a", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved \U0001F600 a-b a)");
    }
    {
        auto receiver = new UnresolvedPermission("123", ")", "(unresolved ", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved 123 ) (unresolved )");
    }
    {
        auto receiver = new UnresolvedPermission("0", "a-b", "\u00E9t\u00E9", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved 0 a-b \u00E9t\u00E9)");
    }
    {
        auto receiver = new UnresolvedPermission("a-b", " ", "rw-r--r--", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved a-b   rw-r--r--)");
    }
    {
        auto receiver = new UnresolvedPermission("\U0001F600", "0", "rwx", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved \U0001F600 0 rwx)");
    }
    {
        auto receiver = new UnresolvedPermission("\uFFFD", "\uFFFD", "\uFFFD", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved \uFFFD \uFFFD \uFFFD)");
    }
    {
        auto receiver = new UnresolvedPermission("123", ")", "\uFFFD", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved 123 ) \uFFFD)");
    }
    {
        auto receiver = new UnresolvedPermission("0", "0", "\uFFFD", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved 0 0 \uFFFD)");
    }
    {
        auto receiver = new UnresolvedPermission("0", "\uFFFD", "", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved 0 \uFFFD )");
    }
    {
        auto receiver = new UnresolvedPermission("rwx", "\uFFFD", "ABC", cast(Certificate[]) null);
        assert(receiver.toString() == "(unresolved rwx \uFFFD ABC)");
    }
}
// port:end
