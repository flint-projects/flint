// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** A binary operation. */
@FunctionalInterface
public interface Op {
    int apply(int a, int b);
}
