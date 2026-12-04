// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B54: try-with-resources. */
public final class Resources {
    // Derived from J2ObjC `RewriterTest#testTryWithResourceNoCatchOrFinally`, Copyright Google Inc., Apache License 2.0; changed: BufferedReader to a local AutoCloseable Res, IOException to Failure.
    static int one(int v) throws Failure {
        try (Res br = new Res(v)) {
            return br.read();
        }
    }

    // Derived from J2ObjC `RewriterTest#testTryWithMultipleResourceNoCatchOrFinally`, Copyright Google Inc., Apache License 2.0; changed: the same changes.
    static int two(int v) throws Failure {
        try (Res br = new Res(v);
             Res br2 = new Res(v + 1)) {
            return br.read() + br2.read();
        }
    }

    // Derived from J2ObjC `RewriterTest#testTryWithResourceAndCatch`, Copyright Google Inc., Apache License 2.0; changed: the same changes; the catch returns -1.
    static int caught(int v) {
        try (Res br = new Res(v)) {
            return br.read();
        } catch (Failure e) {
            return -1;
        }
    }

    // Derived from J2ObjC `RewriterTest#testTryWithResourceOnEffectivelyFinalVariable`, Copyright Google Inc., Apache License 2.0; changed: the same changes.
    static int variable(int v) throws Failure {
        Res br = new Res(v);
        try (br) {
            return br.read();
        }
    }
}
