// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b7;

public class Point {
    public static final Point ORIGIN = new Point(0);
    private static final Point UNIT = new Point(1);
    public static final Point MADE = make();
    public static final int SIZE = Integer.parseInt("2");
    private final int x;
    private Point(int x) {
        this.x = x;
    }
    public static Point make() {
        return new Point(2);
    }
    public boolean isOrigin() {
        return this == ORIGIN;
    }
    public static Point unit() {
        return UNIT;
    }
    public static Point made() {
        return MADE;
    }
}
