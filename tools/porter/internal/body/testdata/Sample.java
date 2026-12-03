package p;

// Fixtures for the body translator's tests (original code).
public class Sample {
    private int count;
    static final int LIMIT = 10;

    static int clamp(int v) {
        if (v < 0) {
            return 0;
        } else if (v > LIMIT) {
            return LIMIT;
        }
        return v;
    }

    static int bits(int x, long y, int s) {
        int a = x << s;
        long b = y >>> 3;
        int c = x >>> 40;
        return a + (int) b + c / 4 + 0xFFFFFFFF + 017;
    }

    static char upper(char c) {
        return c >= 'a' && c <= 'z' ? (char) (c - 32) : c;
    }

    static int loops(int n) {
        int sum = 0;
        for (int i = 0; i < n; i++) {
            if (i % 3 == 0) {
                continue;
            }
            sum += i;
        }
        while (sum > 100) {
            sum -= 7;
        }
        return sum;
    }

    static int sw(int k) {
        int r = 0;
        switch (k) {
            case 1:
                r = 10;
            case 2:
                r += 20;
                break;
            case 3:
            case 4:
                return -1;
            default:
                r = 5;
        }
        return r;
    }

    static String text(boolean b) {
        return b ? "yesé" : "no" + "\t";
    }

    static String tagged(String s) {
        return s + "-" + "x";
    }

    int next() {
        count++;
        return count;
    }

    static int divide(int a, int b) {
        return a / b;
    }

    static int narrow(double d) {
        return (int) d;
    }

    static boolean empty(String s) {
        @SuppressWarnings("unused") int unused = 0;
        return s.isEmpty() || s.equals("x");
    }

    static int hash(Object o, int k) {
        int n = o.hashCode();
        return n + k;
    }

    static boolean either(boolean b, Object o) {
        return b && o.hashCode() == 1;
    }

    public boolean equals(Object obj) {
        if (this == obj) return true;
        if (!(obj instanceof Sample other)) return false;
        return count == other.count;
    }

    static void check(String s, Object o) {
        if (s == null) throw new NullPointerException("s");
        assert o != null;
    }

    void clearValue() { value = null; }

    boolean hasValue() { return value != null; }

    static void parkIt(Object blocker) { LockSupport.park(blocker); }

    void parkU(long nanos) { U.park(false, nanos + 1); }
    void awaitHere(long ms) throws InterruptedException { wait(ms); }
    static void wake(Sample other) { other.notifyAll(); }

    void setCount(int count) { this.count = count + this.count; }

    synchronized int bump() { count += 1; return count; }
    static void bumpOther(Sample other) { synchronized (other) { other.notifyAll(); } }
    static int hashOr(boolean b, Object o) {
        int n = 0;
        if (b)
            n = 1;
        else
            n = o.hashCode();
        return n;
    }
}
