// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package o4;

public class Pair<A> {
    public Pair() {
    }
    public static int twice(int x) {
        return x * 2;
    }
    public final A self(A a) {
        return a;
    }
    public A get(A a) {
        return a;
    }
}
