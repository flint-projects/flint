// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

public class Wallet<T> {
    @Nullable
    public String label;
    @Nullable
    public Money cash;
    public java.util.List<? extends Number> amounts;
    public Ref<?> ref;
    public class Inner {
        public int n;
        public void take(T t) {
        }
    }
}
