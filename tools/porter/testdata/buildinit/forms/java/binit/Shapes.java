// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Shapes {
    static final class Point {
        final int x;
        final int y;
        Point(int x, int y) {
            this.x = x;
            this.y = y;
        }
    }
    static final class Node {
        Node next;
        final String name;
        Node(String name) {
            this.name = name;
        }
    }
    public static final Point ORIGIN = new Point(0, 0);
    public static final Point UNIT = new Point(1, 1);
    public static final Point SAME = ORIGIN;
    private static final int[] TABLE = {1, 2, 3};
    public static final String NAME = "shapes" + TABLE.length;
    public static final long BIG = (long) Integer.MAX_VALUE * 4;
    public static final double HALF = 1.0 / TABLE[1];
    public static final Node RING;
    static {
        Node a = new Node("a");
        Node b = new Node("b");
        a.next = b;
        b.next = a;
        RING = a;
    }
    public static int table(int i) {
        return TABLE[i];
    }
}
