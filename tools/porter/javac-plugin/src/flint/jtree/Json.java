// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * A deterministic JSON writer: objects keep their insertion order, so the same tree always writes the same bytes.
 * Values are {@code null}, {@link String}, {@link Boolean}, {@link Integer}, {@link Long}, {@link Obj} and
 * {@link List}.
 */
final class Json {
    private Json() {
    }

    /** An object whose keys keep their insertion order. */
    static final class Obj {
        final Map<String, Object> map = new LinkedHashMap<>();

        Obj put(String key, Object value) {
            if (value != null) {
                map.put(key, value);
            }
            return this;
        }

        /** Puts a list only when it is not empty. */
        Obj list(String key, List<?> value) {
            if (value != null && !value.isEmpty()) {
                map.put(key, value);
            }
            return this;
        }

        /** Puts {@code true} only when the flag is set. */
        Obj flag(String key, boolean value) {
            if (value) {
                map.put(key, Boolean.TRUE);
            }
            return this;
        }

        Object get(String key) {
            return map.get(key);
        }
    }

    static Obj obj() {
        return new Obj();
    }

    static List<Object> list() {
        return new ArrayList<>();
    }

    /** Writes the value with two-space indentation for objects and lists of objects, compact otherwise. */
    static String write(Object value) {
        StringBuilder b = new StringBuilder(1 << 16);
        write(b, value, 0);
        b.append('\n');
        return b.toString();
    }

    private static boolean scalar(Object v) {
        return !(v instanceof Obj) && !(v instanceof List);
    }

    private static boolean flat(Object v) {
        if (v instanceof List<?> l) {
            for (Object x : l) {
                if (!scalar(x)) {
                    return false;
                }
            }
            return true;
        }
        return scalar(v);
    }

    private static void indent(StringBuilder b, int depth) {
        b.append('\n');
        for (int i = 0; i < depth; i++) {
            b.append(' ');
        }
    }

    private static void write(StringBuilder b, Object v, int depth) {
        if (v == null) {
            b.append("null");
        } else if (v instanceof String s) {
            string(b, s);
        } else if (v instanceof Boolean || v instanceof Integer || v instanceof Long) {
            b.append(v);
        } else if (v instanceof Obj o) {
            if (o.map.isEmpty()) {
                b.append("{}");
                return;
            }
            // An object whose values are all scalars or flat lists stays on one line: the trees are deep, and one
            // line per node keeps the files small and diffable.
            boolean oneLine = true;
            for (Object x : o.map.values()) {
                if (!flat(x)) {
                    oneLine = false;
                    break;
                }
            }
            b.append('{');
            boolean first = true;
            for (Map.Entry<String, Object> e : o.map.entrySet()) {
                if (!first) {
                    b.append(oneLine ? ", " : ",");
                }
                first = false;
                if (!oneLine) {
                    indent(b, depth + 1);
                }
                string(b, e.getKey());
                b.append(": ");
                write(b, e.getValue(), depth + 1);
            }
            if (!oneLine) {
                indent(b, depth);
            }
            b.append('}');
        } else if (v instanceof List<?> l) {
            if (l.isEmpty()) {
                b.append("[]");
                return;
            }
            boolean oneLine = flat(l);
            b.append('[');
            boolean first = true;
            for (Object x : l) {
                if (!first) {
                    b.append(oneLine ? ", " : ",");
                }
                first = false;
                if (!oneLine) {
                    indent(b, depth + 1);
                }
                write(b, x, depth + 1);
            }
            if (!oneLine) {
                indent(b, depth);
            }
            b.append(']');
        } else {
            throw new IllegalArgumentException("not a JSON value: " + v.getClass());
        }
    }

    static void string(StringBuilder b, String s) {
        b.append('"');
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '"' -> b.append("\\\"");
                case '\\' -> b.append("\\\\");
                case '\n' -> b.append("\\n");
                case '\r' -> b.append("\\r");
                case '\t' -> b.append("\\t");
                default -> {
                    if (c < 0x20 || c >= 0x7f) {
                        // ASCII output: lone surrogates and every non-ASCII char round-trip as \\u escapes.
                        b.append(String.format("\\u%04x", (int) c));
                    } else {
                        b.append(c);
                    }
                }
            }
        }
        b.append('"');
    }
}
