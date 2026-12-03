// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import javax.lang.model.type.TypeKind;

/**
 * Java's constant-expression arithmetic (JLS 15.29) on boxed values, evaluated by the JVM's own operators so every
 * overflow, rounding and shift rule is Java's. A value is a Boolean, Character, Byte, Short, Integer, Long, Float,
 * Double or String; {@code null} means "not constant".
 */
final class ConstFold {
    private ConstFold() {
    }

    /** The schema's text for a constant of the expression's type (see jtree-schema.md, "Constants"). */
    static String text(Object v) {
        if (v instanceof Character c) {
            return Integer.toString(c);
        }
        if (v instanceof String s) {
            return s;
        }
        return String.valueOf(v);
    }

    static Object coerce(Object v, TypeKind k) {
        if (v == null) {
            return null;
        }
        if (v instanceof String || v instanceof Boolean) {
            return (k == TypeKind.DECLARED && v instanceof String) || (k == TypeKind.BOOLEAN && v instanceof Boolean)
                    ? v : null;
        }
        switch (k) {
            case BYTE: return (byte) asLong(v);
            case SHORT: return (short) asLong(v);
            case CHAR: return (char) asLong(v);
            case INT: return (int) asLong(v);
            case LONG: return asLong(v);
            case FLOAT: return asFloat(v);
            case DOUBLE: return asDouble(v);
            default: return null;
        }
    }

    private static boolean floating(Object v) {
        return v instanceof Float || v instanceof Double;
    }

    // Floating values convert with Java's own narrowing (casts), integral ones keep every bit.
    static long asLong(Object v) {
        if (v instanceof Character c) {
            return c;
        }
        if (v instanceof Float f) {
            return (long) f.floatValue();
        }
        if (v instanceof Double d) {
            return (long) d.doubleValue();
        }
        return ((Number) v).longValue();
    }

    static float asFloat(Object v) {
        if (v instanceof Character c) {
            return c;
        }
        if (v instanceof Double d) {
            return (float) d.doubleValue();
        }
        if (v instanceof Float f) {
            return f;
        }
        return (float) ((Number) v).longValue();
    }

    static double asDouble(Object v) {
        if (v instanceof Character c) {
            return c;
        }
        if (v instanceof Float f) {
            return f;
        }
        if (v instanceof Double d) {
            return d;
        }
        return (double) ((Number) v).longValue();
    }

    /** Unary {@code op} on a value already of the expression's promoted type {@code k}. */
    static Object unary(String op, Object v, TypeKind k) {
        if (v == null) {
            return null;
        }
        if (op.equals("!")) {
            return v instanceof Boolean b ? !b : null;
        }
        v = coerce(v, k);
        if (v == null) {
            return null;
        }
        switch (k) {
            case INT -> {
                int x = (Integer) v;
                return switch (op) { case "-" -> -x; case "+" -> x; case "~" -> ~x; default -> null; };
            }
            case LONG -> {
                long x = (Long) v;
                return switch (op) { case "-" -> -x; case "+" -> x; case "~" -> ~x; default -> null; };
            }
            case FLOAT -> {
                float x = (Float) v;
                return switch (op) { case "-" -> -x; case "+" -> x; default -> null; };
            }
            case DOUBLE -> {
                double x = (Double) v;
                return switch (op) { case "-" -> -x; case "+" -> x; default -> null; };
            }
            default -> {
                return null;
            }
        }
    }

    /**
     * Binary {@code op} with operands promoted to {@code operand} (the promoted operand type; DECLARED for string
     * concatenation, BOOLEAN for logical operators).
     */
    static Object binary(String op, Object l, Object r, TypeKind operand) {
        if (l == null || r == null) {
            return null;
        }
        if (operand == TypeKind.DECLARED) {
            return op.equals("+") ? str(l) + str(r) : null;
        }
        if (operand == TypeKind.BOOLEAN) {
            if (!(l instanceof Boolean a) || !(r instanceof Boolean b)) {
                return null;
            }
            return switch (op) {
                case "&&", "&" -> a && b;
                case "||", "|" -> a || b;
                case "^" -> a ^ b;
                case "==" -> a == b;
                case "!=" -> a != b;
                default -> null;
            };
        }
        if (op.equals("<<") || op.equals(">>") || op.equals(">>>")) {
            long n = asLong(r);
            if (operand == TypeKind.LONG) {
                long x = asLong(l);
                return switch (op) { case "<<" -> x << n; case ">>" -> x >> n; default -> x >>> n; };
            }
            int x = (int) asLong(l);
            return switch (op) { case "<<" -> x << n; case ">>" -> x >> n; default -> x >>> n; };
        }
        if (floating(l) && !(operand == TypeKind.FLOAT || operand == TypeKind.DOUBLE)) {
            return null;
        }
        switch (operand) {
            case INT -> {
                int a = (int) asLong(l), b = (int) asLong(r);
                return switch (op) {
                    case "+" -> a + b; case "-" -> a - b; case "*" -> a * b;
                    case "/" -> b == 0 ? null : a / b; case "%" -> b == 0 ? null : a % b;
                    case "&" -> a & b; case "|" -> a | b; case "^" -> a ^ b;
                    case "<" -> a < b; case ">" -> a > b; case "<=" -> a <= b; case ">=" -> a >= b;
                    case "==" -> a == b; case "!=" -> a != b;
                    default -> null;
                };
            }
            case LONG -> {
                long a = asLong(l), b = asLong(r);
                return switch (op) {
                    case "+" -> a + b; case "-" -> a - b; case "*" -> a * b;
                    case "/" -> b == 0 ? null : a / b; case "%" -> b == 0 ? null : a % b;
                    case "&" -> a & b; case "|" -> a | b; case "^" -> a ^ b;
                    case "<" -> a < b; case ">" -> a > b; case "<=" -> a <= b; case ">=" -> a >= b;
                    case "==" -> a == b; case "!=" -> a != b;
                    default -> null;
                };
            }
            case FLOAT -> {
                float a = asFloat(l), b = asFloat(r);
                return switch (op) {
                    case "+" -> a + b; case "-" -> a - b; case "*" -> a * b; case "/" -> a / b; case "%" -> a % b;
                    case "<" -> a < b; case ">" -> a > b; case "<=" -> a <= b; case ">=" -> a >= b;
                    case "==" -> a == b; case "!=" -> a != b;
                    default -> null;
                };
            }
            case DOUBLE -> {
                double a = asDouble(l), b = asDouble(r);
                return switch (op) {
                    case "+" -> a + b; case "-" -> a - b; case "*" -> a * b; case "/" -> a / b; case "%" -> a % b;
                    case "<" -> a < b; case ">" -> a > b; case "<=" -> a <= b; case ">=" -> a >= b;
                    case "==" -> a == b; case "!=" -> a != b;
                    default -> null;
                };
            }
            default -> {
                return null;
            }
        }
    }

    /** String conversion (JLS 5.1.11) of a constant. */
    static String str(Object v) {
        return String.valueOf(v);
    }
}
