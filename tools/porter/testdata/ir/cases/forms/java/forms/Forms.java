// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

import java.io.IOException;

/** The second FIR seed case (tools/porter/testdata/ir/forms): statements and declarations Sample.java lacks. */
public final class Forms implements Shape {
    static final double HALF = 0.5;
    static final float THIRD = 1f / 3;
    static final char SIGMA = 'Σ';
    static final String GREEK = "αβ";
    static int created;

    static {
        created = -1;
    }

    private final int[] cells;

    public Forms(int n) {
        if (n < 0) {
            throw new IllegalArgumentException("n < 0: " + n);
        }
        cells = new int[n];
        created++;
    }

    @Override
    public double area() {
        double total = 0;
        int i = 0;
        while (i < cells.length) {
            total += cells[i] * HALF;
            i++;
        }
        do {
            i--;
        } while (i > 0);
        return total;
    }

    int find(int[][] grid, int want) {
        int hits = 0;
        outer:
        for (int r = 0, c = 0; r < grid.length; r++) {
            for (c = 0; c < grid[r].length; c++) {
                if (grid[r][c] == want) {
                    hits++;
                    continue outer;
                }
                if (grid[r][c] < 0) {
                    break outer;
                }
            }
        }
        return hits;
    }

    static String kind(String s, Color color) {
        switch (s) {
            case "a":
                return "first";
            default:
                break;
        }
        switch (color) {
            case RED:
                return "warm";
            default:
                return color.name();
        }
    }

    static int guarded(Object o) throws IOException {
        try {
            if (!(o instanceof Number)) {
                throw new IOException("not a number");
            }
            return ((Number) o).intValue();
        } catch (IllegalStateException | ClassCastException e) {
            return -1;
        } finally {
            created = 0;
        }
    }
}

interface Shape {
    double area();

    default boolean empty() {
        return area() == 0;
    }
}

enum Color {
    RED("r"), GREEN("g");

    private final String code;

    Color(String code) {
        this.code = code;
    }

    String code() {
        return code;
    }
}

record Point(int x, int y) {
    Point {
        if (x < 0) {
            throw new IllegalArgumentException();
        }
    }

    int sum() {
        return x + y;
    }
}
