// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b5;

/** B5's golden case: a superclass whose members the subclass reaches without a qualifier (B30) and through super. */
public class Base {
    protected static final int LIMIT = 8;
    protected int level;

    protected Base(int level) {
        this.level = level;
    }

    protected int size() {
        return level;
    }

    public int next(int step) {
        return level + step;
    }
}
