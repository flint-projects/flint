// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

/** CL83: CharacterData's tables, a non-Latin-1 literal's UTF-16 units, read by element only. */
final class Tables {
    static final char[] X = ("䠀ဏA").toCharArray();
    static final char[] Y = "été".toCharArray();

    static int at(int i) {
        return X[i] + Y[i % Y.length];
    }
}
