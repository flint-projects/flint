// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B56: boxed updates. */
public final class Boxed {
    private Integer count = 0;

    // Derived from J2ObjC `AutoboxerTest#testBoxedLhsOperatorAssignment`, Copyright Google Inc., Apache License 2.0; changed: Integer and Long locals, returned.
    static long assignOps(int i, long l) {
        Integer a = 10;
        a += i;
        a -= 2;
        a *= 3;
        Long b = 5L;
        b += l;
        b <<= 2;
        return a + b;
    }

    // Derived from J2ObjC `AutoboxerTest#testBoxedIncrementAndDecrement`, Copyright Google Inc., Apache License 2.0; changed: Integer and Short, statements only.
    static int incDec() {
        Integer i = 1;
        i++;
        ++i;
        i--;
        Short s = 4;
        s++;
        return i + s;
    }

    int field(int n) {
        count += n;
        count++;
        return count;
    }

    static int asValue(Integer i) {
        int j = i++;
        return j;
    }
}
