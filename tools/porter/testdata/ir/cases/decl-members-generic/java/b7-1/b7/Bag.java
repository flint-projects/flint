// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b7;

/** decl-members-generic */
public class Bag<E> extends Base<E> {
    @Override
    public boolean contains(Object o) {
        return o == null;
    }
    @Override
    public Object[] toArray() {
        return null;
    }
    @Override
    public int indexOf(Object o) {
        return contains(o) ? 0 : -1;
    }
}
