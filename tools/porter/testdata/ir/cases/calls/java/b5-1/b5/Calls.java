// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b5;

import static java.lang.Math.abs;

import java.util.Objects;

/** B5's golden case: calls, null checks and evaluation order (calls, nulls, order). */
public final class Calls extends Base {
    private final String name;
    private Calls peer;
    private int[] cells;
    private int count;

    Calls(String name, int level) {
        super(level);
        this.name = Objects.requireNonNull(name, "name");
    }

    Calls(int level) {
        this("anonymous", level);
    }

    int own(int a, int b) {
        return twice(a) + Math.max(a, b) + abs(b);
    }

    static int twice(int v) {
        return v * 2;
    }

    int inherited() {
        return size() + level + LIMIT + super.next(1);
    }

    int through(Calls other, Base base) {
        int v = other.own(1, 2);
        return v + base.next(level);
    }

    int chained(Calls other) {
        return other.peer().own(count, 3);
    }

    Calls peer() {
        return peer;
    }

    boolean strings(String s, String t) {
        return s.length() > 2 && !s.isEmpty() && s.equals(t);
    }

    int[] copy() {
        return cells.clone();
    }

    void thrown(int v) {
        if (v < 0) {
            throw new IllegalArgumentException("negative: " + "value");
        }
        if (v > 100) {
            throw new Failure();
        }
        count = v;
    }

    void guards(String s, Calls c) {
        if (s == null) throw new NullPointerException("s");
        Objects.requireNonNull(c);
        Objects.requireNonNull(s, "s");
        count = c.count;
    }

    boolean equalsTo(Object o) {
        if (!(o instanceof Calls other)) {
            return false;
        }
        return count == other.count && o instanceof Base;
    }

    Base make(int level) {
        return new Calls(level);
    }

    int afterEffect(Calls other) {
        return twice(count) + other.own(1, 2);
    }

    int conditional(Calls other, boolean p) {
        return p ? other.own(1, 2) : 0;
    }

    int loop(Calls other) {
        int n = 0;
        while (other.own(n, 1) < 10) {
            n++;
        }
        return n;
    }

    int elseIf(Calls other, boolean p) {
        if (p) {
            return 1;
        } else if (other.own(1, 2) > 0) {
            return 2;
        }
        return 3;
    }

    int effectArgs(Calls other) {
        return other.peer().own(twice(count), 1);
    }

    int nested(boolean p, Calls other) {
        if (p)
            return other.own(1, 2);
        return 0;
    }
}
