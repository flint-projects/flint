// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
// Methods marked "Derived from J2ObjC" take their Java input from google/j2objc's translator tests
// (master 9a3cb3aefefc, Apache License 2.0); the expected D and the oracle checks are Flint's own.
package forms;

/** B51 and B52: switch expressions and patterns. */
public final class Switches {
    static final int PLACES = 1 << 1;
    private int first;
    private int second;
    private int[] rest;

    // Derived from J2ObjC `SwitchRewriterTest#testSimpleSwitchExpression`, Copyright Google Inc., Apache License 2.0; changed: int fields for Object ones.
    public int get(int index) {
        return switch (index) {
            case 0 -> first;
            case 1 -> second;
            default -> rest[index - 2];
        };
    }

    // Derived from J2ObjC `SwitchRewriterTest#testMultipleCasesSwitchExpression`, Copyright Google Inc., Apache License 2.0; changed: fewer labels.
    public static boolean matches(char c) {
        return switch (c) {
            case '\t', '\n', '\f', '\r', ' ' -> true;
            case '\u2007' -> false;
            default -> c >= '\u2000' && c <= '\u200a';
        };
    }

    // Derived from J2ObjC `SwitchRewriterTest#testYieldInCaseBlock`, Copyright Google Inc., Apache License 2.0; changed: an int result, IllegalStateException for AssertionError.
    public static long checkedPow(long b, int k) {
        return switch ((int) b) {
            case 2 -> {
                if (k > 62) {
                    k = 62;
                }
                yield 1L << k;
            }
            default -> throw new IllegalStateException();
        };
    }

    // Derived from J2ObjC `SwitchRewriterTest#testSavedSwitchExpression`, Copyright Google Inc., Apache License 2.0; changed: none.
    static String saved(int choice) {
        String foo = "foo";
        String result = switch (choice) {
            case 1 -> foo;
            case 2 -> "Hello";
            default -> {
                yield "World";
            }
        };
        return result;
    }

    // Derived from J2ObjC `SwitchRewriterTest#testSwitchExpressionCaseConstantExpression`, Copyright Google Inc., Apache License 2.0; changed: int results.
    public static int constants(int index) {
        return switch (index) {
            case 2 + 1 -> 1;
            case 10 >> PLACES -> 2;
            default -> 0;
        };
    }

    static int nestedYield(int k) {
        return switch (k) {
            case 1 -> {
                int n = 0;
                for (int i = 0; i < 10; i++) {
                    if (i == 3) {
                        yield n;
                    }
                    n += i;
                }
                yield -1;
            }
            default -> 0;
        };
    }

    // Derived from J2ObjC `SwitchConstructRewriterTest#testSwitchCaseWithInstanceOf`, Copyright Google Inc., Apache License 2.0; changed: int results; kept with String, which B25 refuses (a D string is no class).
    static int kind(Object o) {
        return switch (o) {
            case String s -> s.length();
            case Item i -> i.size();
            default -> -1;
        };
    }

    // Derived from J2ObjC `SwitchConstructRewriterTest#testSwitchCaseWithOverlappingGuards`, Copyright Google Inc., Apache License 2.0; changed: Item for String (a D string is no class), int results, no log.
    static int guards(Object o) {
        int r;
        switch (o) {
            case Item i when i.size() > 25 -> r = 3;
            case Item i when i.size() > 5 -> r = 2;
            case Item i -> r = 1;
            default -> r = 0;
        }
        return r;
    }

    // Derived from J2ObjC `SwitchConstructRewriterTest#testBoxedSwitchWithNullCase`, Copyright Google Inc., Apache License 2.0; changed: an Item selector and int results.
    static int nullCase(Item o) {
        return switch (o) {
            case null -> -1;
            case Item i when i.size() > 1 -> 2;
            default -> 1;
        };
    }
}
