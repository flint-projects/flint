// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

public abstract class Part implements Named {
    private final int weight;
    public final String code = "p";

    protected Part(int weight) {
        this.weight = weight;
    }

    public int getWeight() {
        return this.weight;
    }

    public String name() {
        return "part";
    }

    protected abstract void check();

    public final int twice(int x) {
        return x * 2;
    }

    static int count() {
        return 0;
    }

    private void reset() {
    }

    @Override
    public boolean equals(Object o) {
        return o == this;
    }

    @Override
    public int hashCode() {
        return weight;
    }

    @Override
    public String toString() {
        return "Part";
    }
}
