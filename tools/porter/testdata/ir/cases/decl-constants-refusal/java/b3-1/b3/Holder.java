// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

/** decl-constants-refusal */
public class Holder {
    public static final Object LOCK = new Object();
    public static final int COMPUTED = compute();
    public static int counter;
    public static final String TEXT = String.valueOf(1);
    static int compute() {
        return 4;
    }
}
