// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** A source of ints. */
public interface Source {
    boolean more();

    int next();
}
