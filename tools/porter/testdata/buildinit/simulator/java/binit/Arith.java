// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Arith {
    public static final int WRAP = Integer.MAX_VALUE + one();
    public static final long LWRAP = Long.MIN_VALUE - one();
    public static final int SHIFTS = (-17 >> 2) ^ (-17 >>> 28) ^ (1 << 33);
    public static final long LSHIFT = 1L << 65;
    public static final int DIV = -7 / two() + -7 % two();
    public static final char NEXT = (char) ('a' + two());
    public static final double D = one() / 3.0;
    public static final float F = (float) D * 3;
    public static final int FROM_NAN = (int) (0.0 / zero());
    public static final long SAT = (long) 1e300;
    public static final byte NARROW = (byte) 200;
    public static final String TEXT = "n=" + one() + ',' + true + NEXT + LWRAP;
    public static final int SUM;
    public static final int KIND;
    static {
        int s = 0;
        for (int i = 0; i < 10; i++) {
            if (i == 7) {
                continue;
            }
            s += i * i;
        }
        SUM = s;
        int k;
        switch (s % 4) {
            case 0: k = 10; break;
            case 1:
            case 2: k = 20; break;
            default: k = 30;
        }
        KIND = k;
    }
    static int one() {
        return 1;
    }
    static int two() {
        return 2;
    }
    static double zero() {
        return 0.0;
    }
}
