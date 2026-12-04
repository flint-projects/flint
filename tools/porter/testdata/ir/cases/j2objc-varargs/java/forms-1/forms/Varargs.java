// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B57: varargs calls. */
public final class Varargs {
    static int sum(int... values) {
        int s = 0;
        for (int i = 0; i < values.length; i++) {
            s += values[i];
        }
        return s;
    }

    static int first(String prefix, String... rest) {
        return rest.length;
    }

    // Derived from J2ObjC `VarargsRewriterTest#testVarargsOfVariousNodeTypes`, Copyright Google Inc., Apache License 2.0; changed: int varargs, returned.
    static int various(int a) {
        return sum(1, a, a + 1, sum());
    }

    // Derived from J2ObjC `VarargsRewriterTest#testPrimitiveArrayVarargs`, Copyright Google Inc., Apache License 2.0; changed: an int[] passed as the array.
    static int array(int[] values) {
        return sum(values);
    }

    // Derived from J2ObjC `VarargsRewriterTest#testNilVarargs`, Copyright Google Inc., Apache License 2.0; changed: String varargs with no trailing argument and with two.
    static int strings() {
        return first("a") + first("a", "b", "c");
    }

    static int objects(Object o) {
        return objectsOf(o, o);
    }

    static int objectsOf(Object... os) {
        return os.length;
    }
}
