// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

// driverSource is tier 2's InitDriver.java, run by the pinned Temurin in source-launch mode (the oracle's runJava
// pattern). Its input file lists the corpus classes, the build classes in trigger order with their static fields in
// source order, and the forbidden types; it initializes each build class (Class.forName with initialization), walks
// its static fields into the canonical snapshot lines, and finally walks the statics of every other initialized
// corpus class to find objects a build class's graph shares with another class (V16).
//
// Output lines, tab-separated: C class ok|error [reason]; F field value; R field reason (not snapshot-able); O id
// class; A id descriptor; f field value (an object's); v value (an array's); E (end of class); S field other
// root|interior (sharing).
const driverSource = `import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

public class InitDriver {
    static final Set<String> corpus = new HashSet<>();
    static final List<Class<?>> forbidden = new ArrayList<>();
    static final List<String> build = new ArrayList<>();
    static final Map<String, List<String[]>> statics = new LinkedHashMap<>();
    static final StringBuilder out = new StringBuilder();
    // every object of a build class's graph -> the build field whose graph holds it; root values separately
    static final IdentityHashMap<Object, String> owned = new IdentityHashMap<>();
    static final IdentityHashMap<Object, String> roots = new IdentityHashMap<>();
    static final ClassLoader loader = ClassLoader.getSystemClassLoader();

    static final class Obj {
        int id;
        String head;
        List<String> lines = new ArrayList<>();
    }

    public static void main(String[] args) throws Exception {
        for (String line : Files.readAllLines(Path.of(args[0]))) {
            String[] p = line.split("\t");
            switch (p[0]) {
                case "corpus" -> corpus.add(p[1]);
                case "build" -> build.add(p[1]);
                case "field" -> statics.computeIfAbsent(p[1], k -> new ArrayList<>()).add(new String[] {p[2], p[3]});
                case "forbid" -> {
                    try {
                        forbidden.add(Class.forName(p[1], false, loader));
                    } catch (Throwable t) {
                        // a forbidden type this JDK doesn't have
                    }
                }
                default -> throw new IllegalArgumentException(line);
            }
        }
        for (String b : build) {
            Class<?> c;
            try {
                c = Class.forName(b, true, loader);
            } catch (ExceptionInInitializerError e) {
                Throwable t = e.getCause() == null ? e : e.getCause();
                emit("C", "T:" + b, "error", t.getClass().getName() + ": " + oneLine(t.getMessage()));
                continue;
            } catch (Throwable t) {
                emit("C", "T:" + b, "error", t.getClass().getName() + ": " + oneLine(t.getMessage()));
                continue;
            }
            emit("C", "T:" + b, "ok");
            IdentityHashMap<Object, Integer> ids = new IdentityHashMap<>();
            List<Obj> objs = new ArrayList<>();
            for (String[] f : statics.getOrDefault(b, List.of())) {
                walkStatic(c, f[0], f[1], ids, objs);
            }
            for (Obj o : objs) {
                out.append(o.head).append('\n');
                for (String l : o.lines) {
                    out.append(l).append('\n');
                }
            }
            emit("E");
        }
        sharing();
        System.out.print(out);
        System.out.flush();
    }

    static String oneLine(String s) {
        return s == null ? "" : s.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ');
    }

    static void emit(String... parts) {
        out.append(String.join("\t", parts)).append('\n');
    }

    // one class's ids run over all its static fields: two fields that hold one object name one id
    static void walkStatic(Class<?> c, String name, String sym, IdentityHashMap<Object, Integer> ids, List<Obj> objs) {
        Object v;
        Class<?> type;
        try {
            Field f = c.getDeclaredField(name);
            f.setAccessible(true);
            v = f.get(null);
            type = f.getType();
        } catch (Throwable t) {
            emit("R", sym, "reflection: " + t.getClass().getSimpleName() + ": " + oneLine(t.getMessage()));
            return;
        }
        if (type.isPrimitive()) {
            emit("F", sym, prim(type, v));
            return;
        }
        // an enum's own constant is walked as the object it is (its name, ordinal and fields); every other reference
        // to an enum constant names it
        boolean self = v instanceof Enum<?> e && enumRef(e).equals("e:" + sym);
        String why = self ? checkObject(v, Collections.newSetFromMap(new IdentityHashMap<>()))
            : check(v, Collections.newSetFromMap(new IdentityHashMap<>()));
        if (why != null) {
            emit("R", sym, why);
            return;
        }
        selfRoot = self ? v : null;
        String value = value(v, ids, objs, sym);
        selfRoot = null;
        if (v != null && ids.containsKey(v)) {
            roots.putIfAbsent(v, sym);
        }
        emit("F", sym, value);
    }

    static String prim(Class<?> t, Object v) {
        if (t == boolean.class) return ((Boolean) v) ? "true" : "false";
        if (t == char.class) return Integer.toString((Character) v);
        if (t == float.class) return "f:" + Float.floatToRawIntBits((Float) v);
        if (t == double.class) return "d:" + Double.doubleToRawLongBits((Double) v);
        return v.toString();
    }

    static String str(String s) {
        StringBuilder b = new StringBuilder("s:");
        for (int i = 0; i < s.length(); i++) {
            if (i > 0) b.append(' ');
            b.append(Integer.toHexString(s.charAt(i)));
        }
        return b.toString();
    }

    static String enumRef(Enum<?> e) {
        Class<?> d = e.getDeclaringClass();
        return "e:F:" + d.getName() + "." + e.name() + ":" + d.descriptorString();
    }

    static boolean boxed(Object v) {
        return v instanceof Integer || v instanceof Long || v instanceof Short || v instanceof Byte
            || v instanceof Character || v instanceof Boolean || v instanceof Float || v instanceof Double;
    }

    // the canonical field order: from the top superclass down, each class's instance fields sorted by symbol
    static List<Field> fieldsOf(Class<?> c) {
        List<Class<?>> chain = new ArrayList<>();
        for (Class<?> k = c; k != null && k != Object.class; k = k.getSuperclass()) chain.add(k);
        Collections.reverse(chain);
        List<Field> outList = new ArrayList<>();
        for (Class<?> k : chain) {
            List<Field> own = new ArrayList<>();
            for (Field f : k.getDeclaredFields()) {
                if (Modifier.isStatic(f.getModifiers())) continue;
                try {
                    f.setAccessible(true);
                } catch (Throwable t) {
                    // read fails later and is reported there
                }
                own.add(f);
            }
            own.sort((a, b) -> sym(a).compareTo(sym(b)));
            outList.addAll(own);
        }
        return outList;
    }

    static String sym(Field f) {
        return "F:" + f.getDeclaringClass().getName() + "." + f.getName() + ":" + f.getType().descriptorString();
    }

    // the enum constant whose own static is being walked: its object, not its name
    static Object selfRoot;

    // why a value's graph can't be snapshotted (null when it can)
    static String check(Object v, Set<Object> seen) {
        if (v == null || v instanceof String || !seen.add(v)) return null;
        if (v instanceof Enum<?> e) {
            return corpus.contains(e.getDeclaringClass().getName()) ? null
                : "an enum constant of " + e.getDeclaringClass().getName() + ", outside the corpus";
        }
        return checkObject(v, seen);
    }

    // check's object part, which an enum's own constant takes too
    static String checkObject(Object v, Set<Object> seen) {
        seen.add(v);
        Class<?> c = v.getClass();
        if (c.isHidden() || c.getName().contains("$$Lambda")) return "a lambda object (B6)";
        if (v instanceof Class<?>) return "a java.lang.Class (S5)";
        for (Class<?> f : forbidden) {
            if (f.isAssignableFrom(c)) return "a " + f.getName() + " (S5)";
        }
        if (c.isArray()) {
            if (c.getComponentType().isPrimitive()) return null;
            for (Object e : (Object[]) v) {
                String why = check(e, seen);
                if (why != null) return why;
            }
            return null;
        }
        if (v instanceof java.util.IdentityHashMap<?, ?>) return "an IdentityHashMap (S6)";
        // the fields first: an identity-keyed hash table inside is the reason to report (S6), even in a class
        // outside the corpus
        for (Field f : fieldsOf(c)) {
            Object x;
            try {
                f.setAccessible(true);
                x = f.get(v);
            } catch (Throwable t) {
                return "a field of " + c.getName() + " reflection can't read (" + t.getClass().getSimpleName() + ")";
            }
            if (f.getType().isPrimitive()) continue;
            if (f.getName().equals("key") && hashNode(c) && x != null && identityHashed(x)) {
                return "a hash table keyed by identity hash codes (S6: " + x.getClass().getName() + ")";
            }
            String why = check(x, seen);
            if (why != null) return why;
        }
        if (!corpus.contains(c.getName())) return "a " + c.getName() + ", outside the corpus without a snapshot binding";
        return null;
    }

    static boolean hashNode(Class<?> c) {
        for (Class<?> k = c; k != null; k = k.getSuperclass()) {
            String n = k.getName();
            if (n.equals("java.util.HashMap$Node") || n.equals("java.util.Hashtable$Entry")
                || n.equals("java.util.concurrent.ConcurrentHashMap$Node")) return true;
        }
        return false;
    }

    static boolean identityHashed(Object k) {
        if (k instanceof Enum<?>) return true;
        try {
            return k.getClass().getMethod("hashCode").getDeclaringClass() == Object.class;
        } catch (Throwable t) {
            return true;
        }
    }

    static String value(Object v, IdentityHashMap<Object, Integer> ids, List<Obj> objs, String field) {
        if (v == null) return "null";
        if (v instanceof String s) return str(s);
        if (v instanceof Enum<?> e && v != selfRoot) return enumRef(e);
        selfRoot = null; // consumed: a deeper reference to the constant names it
        Integer id = ids.get(v);
        if (id != null) return "@" + id;
        Obj o = new Obj();
        o.id = objs.size() + 1;
        ids.put(v, o.id);
        objs.add(o);
        if (!boxed(v)) owned.putIfAbsent(v, field);
        Class<?> c = v.getClass();
        if (c.isArray()) {
            o.head = "A\t" + o.id + "\t" + c.descriptorString();
            Class<?> ct = c.getComponentType();
            int n = java.lang.reflect.Array.getLength(v);
            for (int i = 0; i < n; i++) {
                Object e = java.lang.reflect.Array.get(v, i);
                o.lines.add("v\t" + (ct.isPrimitive() ? prim(ct, e) : value(e, ids, objs, field)));
            }
            return "@" + o.id;
        }
        o.head = "O\t" + o.id + "\tT:" + c.getName();
        for (Field f : fieldsOf(c)) {
            Object x;
            try {
                x = f.get(v);
            } catch (Throwable t) {
                x = null;
            }
            o.lines.add("f\t" + sym(f) + "\t" + (f.getType().isPrimitive() ? prim(f.getType(), x)
                : value(x, ids, objs, field)));
        }
        return "@" + o.id;
    }

    // the statics of every initialized corpus class: an object of a build class's graph that another static
    // reaches is shared (a root another class's static holds is an alias; anything else can't be D static data)
    static void sharing() {
        Object unsafe = null;
        java.lang.reflect.Method should = null;
        try {
            Class<?> u = Class.forName("jdk.internal.misc.Unsafe");
            unsafe = u.getMethod("getUnsafe").invoke(null);
            should = u.getMethod("shouldBeInitialized", Class.class);
        } catch (Throwable t) {
            emit("X", "no Unsafe.shouldBeInitialized: " + t);
            return;
        }
        List<String> names = new ArrayList<>(corpus);
        Collections.sort(names);
        Set<String> reported = new HashSet<>();
        for (String n : names) {
            Class<?> c;
            try {
                c = Class.forName(n, false, loader);
                if ((Boolean) should.invoke(unsafe, c)) continue; // not initialized: reading would initialize it
            } catch (Throwable t) {
                continue;
            }
            Field[] fs;
            try {
                fs = c.getDeclaredFields();
            } catch (Throwable t) {
                continue;
            }
            for (Field f : fs) {
                if (!Modifier.isStatic(f.getModifiers()) || f.getType().isPrimitive()) continue;
                Object v;
                try {
                    f.setAccessible(true);
                    v = f.get(null);
                } catch (Throwable t) {
                    continue;
                }
                String from = sym(f);
                reach(v, from, true, Collections.newSetFromMap(new IdentityHashMap<>()), reported);
            }
        }
    }

    static void reach(Object v, String from, boolean top, Set<Object> seen, Set<String> reported) {
        if (v == null || v instanceof String || boxed(v) || !seen.add(v)) return;
        // an enum constant is referenced by its name, never shared, and what it holds is reached through it: only
        // its own static's walk goes into it
        if (v instanceof Enum<?> e && !enumRef(e).equals("e:" + from)) return;
        String own = owned.get(v);
        if (own != null && !(v instanceof Enum<?>) && !own.equals(from) && !sameClass(own, from)) {
            String kind = top && from != null && v == rootValue(own) ? "root" : "interior";
            String key = own + "\t" + from + "\t" + kind;
            if (reported.add(key)) emit("S", own, from, kind);
            return;
        }
        Class<?> c = v.getClass();
        if (c.isHidden() || v instanceof Class<?>) return;
        for (Class<?> f : forbidden) {
            if (f.isAssignableFrom(c)) return;
        }
        if (c.isArray()) {
            if (c.getComponentType().isPrimitive()) return;
            for (Object e : (Object[]) v) reach(e, from, false, seen, reported);
            return;
        }
        for (Field f : fieldsOf(c)) {
            if (f.getType().isPrimitive()) continue;
            Object x;
            try {
                f.setAccessible(true);
                x = f.get(v);
            } catch (Throwable t) {
                continue;
            }
            reach(x, from, false, seen, reported);
        }
    }

    static Object rootValue(String field) {
        for (Map.Entry<Object, String> e : roots.entrySet()) {
            if (e.getValue().equals(field)) return e.getKey();
        }
        return null;
    }

    // two fields of one class share objects freely (one class's graph, one id sequence)
    static boolean sameClass(String a, String b) {
        return owner(a).equals(owner(b));
    }

    static String owner(String f) {
        String s = f.substring(2, f.lastIndexOf(':'));
        return s.substring(0, s.lastIndexOf('.'));
    }
}
`
