// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b7;

/** decl-static-init */
public class Blocked {
    public static final Blocked ONE = new Blocked();
    public static final int COUNT;
    static {
        COUNT = 1;
    }
    public static Blocked one() {
        return ONE;
    }
}
