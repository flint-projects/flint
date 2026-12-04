// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B38 and B55: labels. */
public final class Labels {
    // Derived from J2ObjC `RewriterTest#testLabeledBreak`, Copyright Google Inc., Apache License 2.0; changed: a method returning the counter.
    static int labeledBreak() {
        int i = 0;
        outer:
        for (; i < 10; i++) {
            for (int j = 0; j < 10; j++) {
                break outer;
            }
        }
        return i;
    }

    // Derived from J2ObjC `RewriterTest#testLabeledContinue`, Copyright Google Inc., Apache License 2.0; changed: a method returning a count.
    static int labeledContinue() {
        int n = 0;
        outer:
        for (int i = 0; i < 10; i++) {
            for (int j = 0; j < 10; j++) {
                n++;
                continue outer;
            }
        }
        return n;
    }

    // Derived from J2ObjC `RewriterTest#testMultipleLabelsWithSameName`, Copyright Google Inc., Apache License 2.0; changed: two loops, a returned sum.
    static int sameName() {
        int sum = 0;
        outer:
        for (int r = 0; r < 10; r++) {
            for (int s = 0; s < 10; s++) {
                sum += s;
                break outer;
            }
        }
        outer:
        for (int t = 0; t < 10; t++) {
            for (int u = 0; u < 10; u++) {
                sum += t;
                break outer;
            }
        }
        return sum;
    }

    static int block(int v) {
        int r = 0;
        found: {
            for (int i = 0; i < v; i++) {
                if (i * i > v) {
                    r = i;
                    break found;
                }
            }
            r = -1;
        }
        return r;
    }

    static int twice(int v) {
        int r = v;
        check: {
            if (r > 10) {
                break check;
            }
            r += 10;
        }
        check: {
            if (r > 100) {
                break check;
            }
            r *= 2;
        }
        return r;
    }
}
