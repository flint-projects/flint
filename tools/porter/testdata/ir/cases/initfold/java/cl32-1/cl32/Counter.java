// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package cl32;

/** CL57: instance initializers run in each constructor that doesn't start with this(...), after super(...). */
public class Counter {
    private int start = -1;
    private int count;
    private boolean on = false;
    private double low = Double.POSITIVE_INFINITY;
    private int[] seen = new int[2];

    {
        int k = start;
        count = k + 2;
    }

    private final int base;

    public Counter() {
        base = 7;
    }

    public Counter(int base) {
        super();
        this.base = base;
    }

    public Counter(int base, int extra) {
        this(base + extra);
    }

    int count() {
        return count + base;
    }
}
