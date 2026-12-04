// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Uses {
    public static final Pair PAIR = new Pair(Arith.SUM, Arith.KIND);
    public static final Pair TWIN = new Pair(3);
    public static final int[][] GRID = new int[2][3];
    public static final String[] WORDS = {"a", "b", Arith.TEXT};
    static {
        for (int i = 0; i < GRID.length; i++) {
            for (int j = 0; j < GRID[i].length; j++) {
                GRID[i][j] = i * 10 + j;
            }
        }
    }
}
