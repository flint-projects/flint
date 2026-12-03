// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b7;

import java.util.List;

public class Refusals<K> {
    public Object[] slots;
    public boolean isBox(Object o) {
        return o instanceof Box<?>;
    }
    @SuppressWarnings("unchecked")
    public K unchecked(Object o) {
        K k = (K) o;
        return k;
    }
    @SuppressWarnings("rawtypes")
    public int raw(List l) {
        List m = l;
        return size();
    }
    public void store(K k) {
        slots[0] = k;
    }
    public int typeArguments() {
        return Box.<String>pick("a", "b") == null ? 0 : 1;
    }
    public int size() {
        return 0;
    }
}
