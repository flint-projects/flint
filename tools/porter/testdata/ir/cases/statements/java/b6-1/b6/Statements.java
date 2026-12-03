// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b6;

/** B6's positive and hazard case: the statements desugar, arrays and control lower. */
public final class Statements {
    private int count;
    private Statements peer;
    private final int[] cells = new int[4];

    synchronized int locked() {
        return count;
    }

    int lockThis(int n) {
        synchronized (this) {
            count += n;
            return count;
        }
    }

    int lockPeer() {
        synchronized (peer) {
            int monitor = 1;
            return monitor + count;
        }
    }

    static int risky(int v) {
        if (v < 0) {
            throw new IllegalStateException();
        }
        return v;
    }

    static int caught(int v) {
        int r = 0;
        try {
            r = risky(v);
        } catch (IllegalStateException e) {
            r = -1;
        } finally {
            r++;
        }
        return r;
    }

    static int multi(int v) {
        try {
            return risky(v);
        } catch (IllegalStateException | IllegalArgumentException e) {
            int fallback = 0;
            return fallback;
        }
    }

    static int fallThrough(int k) {
        switch (k) {
            case 1:
            case 2:
                k++;
            case 3:
                return k;
            default:
                k--;
            case -4:
                break;
        }
        return k;
    }

    static int chars(char c) {
        switch (c) {
            case 'a':
                return 1;
            default:
                return 0;
        }
    }

    static int text(String s) {
        switch (s) {
            case "a":
                return 1;
            case "b":
                return 2;
        }
        return 0;
    }

    static int arrows(int k) {
        int r = 0;
        switch (k) {
            case 1 -> r = 10;
            case 2 -> {
                r = 20;
            }
            default -> throw new IllegalStateException();
        }
        return r;
    }

    static int labels(int n) {
        int found = 0;
        outer:
        for (int i = 0; i < n; i++) {
            for (int j = 0; j < n; j++) {
                if (j == i) {
                    continue outer;
                }
                if (i + j > 5) {
                    break outer;
                }
                found++;
            }
        }
        return found;
    }

    static int sum(int[] a) {
        int s = 0;
        for (int v : a) {
            s += v;
        }
        return s;
    }

    static void checked(int v) {
        assert v > 0 : "positive";
    }

    int arrays(int i) {
        int[] local = {1, 2, 3};
        int[] none = {};
        int[] fresh = new int[i];
        cells[i] = i;
        cells[i] |= 4;
        cells[i]++;
        return fresh.length + none.length + local[i];
    }

    static boolean either(boolean b, Statements o) {
        return b && o.locked() > 0;
    }

    static int spin(Statements o) {
        int n = 0;
        while (o.locked() < 3 && n < 10) {
            n++;
        }
        return n;
    }

    boolean same(Object o) {
        return o instanceof Statements s && s.count == count;
    }

    static int unbraced(boolean b, Statements o) {
        int n = 0;
        if (b)
            n = 1;
        else
            n = o.locked();
        return n;
    }
}
