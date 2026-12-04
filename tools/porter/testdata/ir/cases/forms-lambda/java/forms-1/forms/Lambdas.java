// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** B50: lambdas and method references. */
public final class Lambdas {
    private int base = 3;

    static Op none() {
        return (a, b) -> a + b;
    }

    static Op locals(int k, int m) {
        return (a, b) -> a * k + b * m;
    }

    Op outer(int k) {
        return (a, b) -> a + base + scale(k) + b;
    }

    int scale(int v) {
        return v * base;
    }

    static int twice(int a, int b) {
        return 2 * a + b;
    }

    static Op reference() {
        return Lambdas::twice;
    }

    Op bound() {
        return this::combine;
    }

    int combine(int a, int b) {
        return a - b + base;
    }

    static Op statement(int limit) {
        return (a, b) -> {
            int r = a;
            for (int i = 0; i < b; i++) {
                if (r > limit) {
                    return r;
                }
                r += a;
            }
            return r;
        };
    }

    static Op nested(int k) {
        return (a, b) -> {
            Op inner = (x, y) -> x * k + y;
            return inner.apply(a, b) + inner.apply(b, a);
        };
    }

    static Counter counter() {
        return Item::size;
    }

    static Maker maker() {
        return Item::new;
    }

    static int apply(Op op, int a, int b) {
        return op.apply(a, b);
    }
}
