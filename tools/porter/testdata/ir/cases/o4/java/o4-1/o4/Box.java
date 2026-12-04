// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package o4;

/** o4 */
public class Box<E> {
    private int count;
    private final int limit;
    public Box(int limit) {
        this.limit = limit;
    }
    public int size() {
        return count;
    }
    public boolean isFull() {
        return count >= limit;
    }
    public void clear() {
        count = 0;
    }
    static int nextIndex(int i, int len) {
        return i + 2 < len ? i + 2 : 0;
    }
    public boolean offer(E e) {
        if (isFull())
            return false;
        count++;
        return true;
    }
    public E pick(E a, E b) {
        return count > 0 ? a : b;
    }
    private E choose(E a, E b) {
        return a != null ? a : b;
    }
    public final E either(E a, E b) {
        return choose(a, b);
    }
}
