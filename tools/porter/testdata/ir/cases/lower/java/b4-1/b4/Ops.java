// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b4;

/** B4's golden case: the expressions and conversions the FIR body passes lower (convert, operators, calls, control). */
public final class Ops {
    static final int LIMIT = 10;
    static final String PREFIX = "p";
    private final int count;
    private long total;
    private String name;
    private Object any;
    private int[] cells;
    private Integer boxed;

    Ops(int count, String name) {
        this.count = count;
        this.name = name;
    }

    int literals() {
        int a = 017;
        int b = 0xFFFFFFFF;
        int c = -1;
        int d = -2147483648;
        long e = 12345678901L;
        char f = 'é';
        double g = -1.5;
        float h = 0.1f;
        boolean i = true;
        return a + b + c + d + (int) e + f + (int) g + (int) h + (i ? 1 : 0);
    }

    long arithmetic(int x, int y, long z) {
        int q = x / 3;
        int r = x % y;
        long s = z / y;
        int t = +x;
        int u = -(x * y);
        q /= y;
        byte b = 5;
        b += 300;
        q += 2.5;
        return (q + r) * s + t - u + b;
    }

    int shifts(int x, long y, int n, byte b) {
        int a = x << n;
        long c = y >> 70;
        int d = b >>> 2;
        x <<= n;
        return a ^ d & ~x | (int) c;
    }

    boolean logic(int x, boolean p, boolean q) {
        boolean a = p & q;
        boolean b = !(name != null);
        boolean c = any == null;
        boolean d = cells != null;
        return a || b && c || d && x >= LIMIT;
    }

    String concat(String s, String t) {
        String a = "a" + "b" + s;
        String b = PREFIX + "x";
        String c = "n=" + 1;
        String d = s + (t + "!");
        a += t;
        return a + b + c + d;
    }

    long cond(boolean p, int x, long y, short s) {
        long a = p ? x : y;
        short b = p ? s : 1;
        return a + b;
    }

    double casts(double v, long l) {
        int a = (int) v;
        byte b = (byte) v;
        long c = (long) v;
        int d = (int) l;
        char e = (char) a;
        float f = (float) v;
        return a + b + c + d + e + f;
    }

    int boxing(int x) {
        Integer b = x;
        int y = boxed;
        return b + y;
    }

    int loops(int n) {
        int sum = 0;
        for (int i = 0; i < n; i++) {
            if (i % 2 == 0) {
                continue;
            } else if (i > 100) {
                break;
            }
            sum += i;
        }
        while (sum > 1000) {
            sum -= 7;
        }
        do {
            sum++;
        } while (sum < 0);
        return sum;
    }

    void names(int count) {
        int count_ = count;
        this.total = count_ + this.count;
        cells = null;
        any = null;
    }

    int length() {
        return cells.length;
    }
}
