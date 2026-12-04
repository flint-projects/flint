// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Pair {
    final int left;
    final int right;
    final int[] both = new int[2];
    String label = "pair";
    Pair(int left, int right) {
        this.left = left;
        this.right = right;
        both[0] = left;
        both[1] = right;
    }
    Pair(int same) {
        this(same, same);
        label = "twin";
    }
}
