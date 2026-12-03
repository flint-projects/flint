// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b6;

import java.util.List;

/** B6's refusal case: the statement forms B6's passes keep refused, and the forms they hand on. */
public class Refusals {
    private final Object lock = new Object();

    static synchronized void statik() {
    }

    void onAny() {
        synchronized (lock) {
        }
    }

    @SuppressWarnings("finally")
    static int jumpInFinally(int v) {
        try {
            v++;
        } finally {
            return v;
        }
    }

    static int catchThrowable(int v) {
        try {
            v++;
        } catch (Throwable t) {
            v = 0;
        }
        return v;
    }

    static int groupLocal(int k) {
        switch (k) {
            case 1:
                int x = 2;
                return x;
            default:
                return 0;
        }
    }

    static char[] chars(int n) {
        return new char[n];
    }

    static int[][] nested() {
        return new int[][] {{1}};
    }

    static void storeEffect(int[] a, int[] b) {
        a[0] = b[0];
    }

    static int labeledBlock(int v) {
        block: {
            if (v > 0) {
                break block;
            }
            v = 1;
        }
        return v;
    }

    static int iterable(List<String> l) {
        int n = 0;
        for (String s : l) {
            n++;
        }
        return n;
    }

    static long widened(int[] a) {
        long s = 0;
        for (long v : a) {
            s += v;
        }
        return s;
    }

    static Runnable lambda() {
        return () -> {
        };
    }

    static Object anonymous() {
        return new Object() {
        };
    }

    static int local() {
        class Local {
            int f() {
                return 1;
            }
        }
        return new Local().f();
    }

    static int switchExpression(int k) {
        return switch (k) {
            case 1 -> 10;
            default -> 0;
        };
    }

    static int resources(AutoCloseable c) throws Exception {
        try (c) {
            return 1;
        }
    }
}
