// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package forms;

/** A resource: read() fails for a negative value, close() for a value over 100 or under -100. */
public final class Res implements AutoCloseable {
    private final int value;

    public Res(int value) {
        this.value = value;
    }

    public int read() throws Failure {
        if (value < 0) {
            throw new Failure();
        }
        return value;
    }

    @Override
    public void close() throws Failure {
        if (value > 100 || value < -100) {
            throw new Failure();
        }
    }
}
