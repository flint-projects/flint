// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

/** decl-members-hazard */
public class Fault extends RuntimeException {
    public Fault(@Nullable String message) {
        super(message);
    }
    public Fault(String message, Throwable cause) {
        super(message, cause);
    }
}
