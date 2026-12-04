// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package binit;

public final class Clock {
    public enum Unit {
        NANO(1), MILLI(1_000_000L), SECOND(1_000_000_000L);

        final long scale;
        final long max;

        Unit(long scale) {
            this.scale = scale;
            this.max = Long.MAX_VALUE / scale;
        }
    }

    static final class Span {
        final Unit unit;
        final long n;

        Span(Unit unit, long n) {
            this.unit = unit;
            this.n = n;
        }
    }

    public static final Span ONE_MILLI = new Span(Unit.MILLI, 1);
    public static final Unit DEFAULT = Unit.NANO;
}
