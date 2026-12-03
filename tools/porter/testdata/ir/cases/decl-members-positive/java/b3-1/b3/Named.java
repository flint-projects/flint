// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

/** decl-members-positive */
public interface Named {
    String name();
    default String label() {
        return name();
    }
}
