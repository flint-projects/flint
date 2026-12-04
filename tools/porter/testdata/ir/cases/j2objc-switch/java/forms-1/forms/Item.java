// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** An element. */
public final class Item {
    private final int size;

    public Item(int size) {
        this.size = size;
    }

    public int size() {
        return size;
    }
}
