// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class CycleB {
    public static final int[] Y = {1, 2};
    public static final int[] Z = {CycleA.X == null ? 0 : CycleA.X[0]};
}
