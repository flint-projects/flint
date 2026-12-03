// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

public class Flags {
    volatile int state;
    volatile boolean ready;
    volatile Object owner;
    private int hidden;
    public int keep;
    public void reset() {
    }
    public void touch() {
    }
}
