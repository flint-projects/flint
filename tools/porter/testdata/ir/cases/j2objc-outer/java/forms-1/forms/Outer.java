// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B48: an inner class's enclosing instance. */
public final class Outer {
    private int total;

    int bump(int n) {
        total += n;
        return total;
    }

    // Derived from J2ObjC `OuterReferenceResolverTest#testOuterVarAccess`, Copyright Google Inc., Apache License 2.0; changed: an int field, a returned value.
    final class Inner {
        int read() {
            return total;
        }

    // Derived from J2ObjC `OuterReferenceResolverTest#testQualifiedFieldAccess`, Copyright Google Inc., Apache License 2.0; changed: Outer.this.total written.
        void write(int v) {
            Outer.this.total = v;
        }

    // Derived from J2ObjC `OuterReferenceResolverTest#testInheritedOuterMethod`, Copyright Google Inc., Apache License 2.0; changed: the outer's own method, called unqualified.
        int add(int n) {
            return bump(n);
        }

        int locked() {
            synchronized (Outer.this) {
                return total;
            }
        }
    }
}
