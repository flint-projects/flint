// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** Makes an item. */
@FunctionalInterface
public interface Maker {
    Item make(int size);
}
