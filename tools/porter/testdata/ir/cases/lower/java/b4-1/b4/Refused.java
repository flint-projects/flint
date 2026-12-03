// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b4;

import java.util.ArrayList;
import java.util.List;

/** B4's refusal and hazard case: forms the later slices take, and forms B4 refuses to keep Java's semantics. */
public class Refused {
    private int x;
    private final List<String> names = new ArrayList<>();

    public int call(String s) {
        return s.length();
    }

    void thrown(int v) {
        if (v < 0) {
            throw new IllegalArgumentException("negative");
        }
        x = v;
    }

    int array(int[] a, int i) {
        return a[i];
    }

    int switched(int v) {
        switch (v) {
            case 1:
                return 10;
            default:
                return 0;
        }
    }

    synchronized void locked() {
        x++;
    }

    int generic() {
        List<String> copy = names;
        return x;
    }

    int nested(int a) {
        int b;
        int c = (b = a) + 1;
        return b + c;
    }

    int unboxCall(List<Integer> list) {
        int v = list.get(0);
        return v;
    }

    String nullString() {
        return null;
    }

    int labeled(int n) {
        outer:
        for (int i = 0; i < n; i++) {
            break outer;
        }
        return n;
    }

    public int virtual(int a) {
        return a / x;
    }

    final String text(String s) {
        return s + x;
    }
}
