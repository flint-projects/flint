// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

public class Calls extends Base {
    static int counter;
    public Calls() {
    }
    public <X> Calls(X x) {
    }
    public void all(int... xs) {
    }
    public native long now();
    public <E> E first(java.util.List<E> list) {
        return list.get(0);
    }
    @Deprecated(forRemoval = true)
    public void odd() {
    }
    public void hidden() {
    }
}
