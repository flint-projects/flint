// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** A base class with a constructor argument. */
public abstract class Base {
    protected final int value;

    protected Base(int value) {
        this.value = value;
    }

    abstract int get();
}
