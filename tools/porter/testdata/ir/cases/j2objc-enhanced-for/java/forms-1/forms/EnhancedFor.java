// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

import java.util.List;

/** B53: for-each over an Iterable. */
public final class EnhancedFor {
    // Derived from J2ObjC `EnhancedForRewriterTest#testEnhancedForWithBoxedType`, Copyright Google Inc., Apache License 2.0; changed: Character to Integer (Character has no R5 box), a sum returned.
    static int sum(List<Integer> values) {
        int total = 0;
        for (int v : values) {
            total += v;
        }
        return total;
    }

    // Derived from J2ObjC `EnhancedForRewriterTest#testLabeledEnhancedForLoop`, Copyright Google Inc., Apache License 2.0; changed: the iterator loop only, over Items, counting what it passes.
    static int firstOver(List<Item> items, int limit) {
        int seen = 0;
        testLabel2:
        for (Item o : items) {
            if (o.size() > limit) {
                break testLabel2;
            }
            seen++;
            continue testLabel2;
        }
        return seen;
    }

    static int count(Iterable<Item> items) {
        int n = 0;
        for (Item i : items)
            n += i.size();
        return n;
    }
}
