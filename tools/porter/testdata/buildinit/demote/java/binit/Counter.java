// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Counter {
    static int count;
    public static final int[] START = {count};
    public static void bump() {
        count++;
    }
}
