// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** B49: local and anonymous classes. */
public final class Locals {
    private int count = 2;

    public int getCount() {
        return count;
    }

    // Derived from J2ObjC `AnonymousClassConverterTest#testFinalParameter`, Copyright Google Inc., Apache License 2.0; changed: an Op over an int for a Runnable over an Object.
    static Op capture(final int k) {
        return new Op() {
            public int apply(int a, int b) {
                return a * k + b;
            }
        };
    }

    // Derived from J2ObjC `AnonymousClassConverterTest#testAnonymousClassInvokingOuterMethod`, Copyright Google Inc., Apache License 2.0; changed: an Op whose apply calls it.
    Op invoking() {
        return new Op() {
            public int apply(int a, int b) {
                return Locals.this.getCount() + a * b;
            }
        };
    }

    // Derived from J2ObjC `AnonymousClassConverterTest#testAnonymousClassField`, Copyright Google Inc., Apache License 2.0; changed: Ops, the field read back.
    static Op field() {
        return new Op() {
            int j = 0;

            public int apply(int a, int b) {
                final int i = a;
                Op r2 = new Op() {
                    public int apply(int x, int y) {
                        j = i + 1;
                        return j + x + y;
                    }
                };
                return r2.apply(b, b) + j;
            }
        };
    }

    static Source counting(int limit) {
        class Counter implements Source {
            int at = 0;

            public boolean more() {
                return at < limit;
            }

            public int next() {
                if (!more()) {
                    return -1;
                }
                int v = at;
                at = at + 1;
                return v;
            }
        }
        return new Counter();
    }

    static int withArguments(int v) {
        Base b = new Base(v) {
            int get() {
                return 1;
            }
        };
        return 0;
    }

    static int asType(int limit) {
        class Box {
            int value = 3;
        }
        Box b = new Box();
        return limit;
    }
}
