// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** Sizes an item. */
@FunctionalInterface
public interface Counter {
    int count(Item item);
}
