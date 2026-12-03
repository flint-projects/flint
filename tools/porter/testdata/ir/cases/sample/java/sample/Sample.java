// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package sample;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Function;
import java.util.function.Supplier;

/** Exercises every flint.jtree/1 record: the golden Sample.java.jtree.json is checked by tools/porter tests. */
public class Sample<E extends Comparable<E>> extends Base implements Runnable {
    static final int SHIFT = 1 << 4;
    static final String NAME = "s" + SHIFT + 'c';
    static final long BIG = Integer.MAX_VALUE + 1L;
    static final byte NARROW = (byte) 300;
    private final List<E> items = new ArrayList<>();
    int count;

    Sample() {
    }

    Sample(int n) {
        this();
        count = n;
    }

    @Override
    public void run() {
        synchronized (this) {
            count++;
        }
    }

    static int max(int a, int b) {
        return a > b ? a : b;
    }

    static long max(long a, long b) {
        return a > b ? a : b;
    }

    static int sum(int... xs) {
        int s = 0;
        for (int x : xs) {
            s += x;
        }
        return s;
    }

    static <T> List<T> one(T x) {
        List<T> l = new ArrayList<>();
        l.add(x);
        return l;
    }

    long calls(Integer boxed, short sh) {
        long a = max(sh, 2);          // max(int,int): widening of the short
        long b = max(a, boxed);       // max(long,long): unboxing then widening
        int c = sum(1, 2, 3) + sum();  // varargs
        int d = sum(new int[] {4});    // not varargs
        List<String> l = one("x");     // T inferred as String
        Integer e = c;                 // boxing
        String f = "n=" + c + boxed;   // string conversion
        double g = c / 2;              // int division widened to double
        char h = 'a';
        h += 1;                        // compound with narrowing
        inherited = d;                 // a field of Base
        super.hook();
        hook();
        return a + b + e + f.length() + l.size() + (long) g + h;
    }

    int lambdas(int k) {
        int base = k * 2;
        Function<String, Integer> len = s -> s.length() + base;
        Supplier<List<String>> make = ArrayList::new;
        Function<String, String> trim = String::trim;
        Runnable r = this::run;
        Runnable anon = new Runnable() {
            @Override
            public void run() {
                count += base;
            }
        };
        anon.run();
        r.run();
        return len.apply(trim.apply(" a ")) + make.get().size();
    }

    Object casts(Object o, Sample<E> s) {
        if (o instanceof String str && !str.isEmpty()) {
            return (CharSequence) str;
        }
        Base b = (Base) s;
        return (Sample<?>) b;
    }

    int switches(Integer v) {
        int r = switch (v) {
            case 1 -> 10;
            case 2 -> {
                yield 20;
            }
            default -> 0;
        };
        switch (r) {
        case 10:
            return 1;
        default:
            break;
        }
        return r;
    }

    class Inner {
        int read() {
            return count + inherited;
        }
    }
}

class Base {
    protected int inherited;

    void hook() {
    }
}
