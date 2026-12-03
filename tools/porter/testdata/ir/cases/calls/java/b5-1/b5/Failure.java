// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b5;

/** B5's golden case: a Throwable's this(...) and super(...), which take R8's file and line (B23). */
public class Failure extends RuntimeException {
    public Failure(String message) {
        super(message);
    }

    public Failure() {
        this("failed");
    }
}
