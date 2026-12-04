// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b7;

/** generics */
import java.util.List;

public class Box<E> {
    public int size;
    public E peek() {
        return null;
    }
    public boolean offer(E e) {
        return e != null;
    }
    public E element() {
        E x = peek();
        if (x == null) {
            x = peek();
        }
        return x;
    }
    public boolean add(E e) {
        return offer(e);
    }
    public E[] copy(E[] a) {
        E[] b = a;
        return b;
    }
    public static <T> T pick(T a, T b) {
        T c = a;
        if (c == null) {
            c = b;
        }
        return c;
    }
    public List<E> same(List<E> l) {
        List<E> m = l;
        return m;
    }
}
