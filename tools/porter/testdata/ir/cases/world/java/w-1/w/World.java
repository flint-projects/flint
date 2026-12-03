// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package w;

import java.time.DayOfWeek;
import java.util.Map;
import java.util.Map.Entry;

/**
 * The world FIR case (B1, tools/porter/testdata/ir/cases/world): what the load and world passes need from javac
 * beyond the seed cases, and element IDs from a manifest.
 */
public class World<N extends Number> implements Named {
    /** A lone surrogate: Java strings are UTF-16. */
    public static final String LONE = "\uD800x";
    /** A field typed by a bounded type variable: its descriptor is javac's, Ljava/lang/Number;. */
    protected N amount;
    private int count;

    public World(N amount) {
        this.amount = amount;
    }

    /** External nested types by their binary names: java.util.Map$Entry. */
    public static String first(Map<String, Integer> map) {
        for (Entry<String, Integer> e : map.entrySet()) {
            return e.getKey();
        }
        return null;
    }

    /** A type variable spelled K in the manifest; its erasure is the bound. */
    public static <K extends Comparable<K>> K max(K a, K b) {
        return a.compareTo(b) >= 0 ? a : b;
    }

    /** Overloads the manifest spells by source names: Inner and World.Inner, Object and String. */
    public void put(Inner inner) {
        count++;
    }

    public void put(Object value) {
        count += value == null ? 0 : 1;
    }

    public void put(String... values) {
        String s = "";
        s += values.length;
        count += s.length();
    }

    /** Members javac declares: an enum's values and valueOf, a record's accessors and equals. */
    public int implicit(Pair pair) {
        int n = Level.values().length + Level.valueOf("LOW").ordinal() + DayOfWeek.values().length;
        return pair.left() + (pair.equals(pair) ? n : 0);
    }

    /** I.super.m() and a type pattern in a switch. */
    @Override
    public String name() {
        Object o = Named.super.name();
        return switch (o) {
            case String s -> s;
            default -> String.valueOf(System.out);
        };
    }

    private void hidden(int[][] grid, Map.Entry<?, ?>... entries) {
    }

    /** A member type. */
    public static final class Inner {
    }

    public enum Level {
        LOW, HIGH
    }

    public record Pair(int left, int right) {
    }
}

interface Named {
    default String name() {
        return "named";
    }
}
