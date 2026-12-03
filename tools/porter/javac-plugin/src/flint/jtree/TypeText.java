// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.StringJoiner;

import javax.lang.model.element.Element;
import javax.lang.model.element.ElementKind;
import javax.lang.model.element.ExecutableElement;
import javax.lang.model.element.NestingKind;
import javax.lang.model.element.TypeElement;
import javax.lang.model.element.TypeParameterElement;
import javax.lang.model.element.VariableElement;
import javax.lang.model.type.ArrayType;
import javax.lang.model.type.DeclaredType;
import javax.lang.model.type.ExecutableType;
import javax.lang.model.type.IntersectionType;
import javax.lang.model.type.TypeKind;
import javax.lang.model.type.TypeMirror;
import javax.lang.model.type.TypeVariable;
import javax.lang.model.type.UnionType;
import javax.lang.model.type.WildcardType;
import javax.lang.model.util.Elements;
import javax.lang.model.util.Types;

/**
 * Spells types and symbols for {@code flint.jtree/1}: Java source notation with fully qualified names, no type
 * annotations, and deterministic captured types (javac's own {@code toString} numbers captures by hash code).
 */
final class TypeText {
    private final Types types;
    private final Elements elements;
    /**
     * The binary name of every member type written so far, by canonical name ({@code java.util.Map.Entry} ->
     * {@code java/util/Map$Entry}): a canonical name doesn't say where the package ends, so the unit lists them.
     */
    final java.util.TreeMap<String, String> binaries = new java.util.TreeMap<>();
    /** The captured type variables whose bounds are being written, to cut recursive bounds. */
    private final java.util.ArrayDeque<TypeMirror> printing = new java.util.ArrayDeque<>();

    TypeText(Types types, Elements elements) {
        this.types = types;
        this.elements = elements;
    }

    /** The name a type element is written with: its canonical name, else (local and anonymous classes) binary. */
    String name(TypeElement e) {
        NestingKind n = e.getNestingKind();
        if (n == NestingKind.LOCAL || n == NestingKind.ANONYMOUS) {
            return elements.getBinaryName(e).toString();
        }
        String q = e.getQualifiedName().toString();
        if (q.isEmpty()) {
            return elements.getBinaryName(e).toString();
        }
        if (n == NestingKind.MEMBER) {
            member(e);
        }
        return q;
    }

    /** Records a member type's binary name when its canonical name doesn't spell it. */
    private void member(TypeElement e) {
        String q = e.getQualifiedName().toString();
        String b = internal(e);
        if (!q.isEmpty() && !b.equals(q.replace('.', '/'))) {
            binaries.put(q, b);
        }
    }

    /** The JVM binary name with slashes: {@code java/util/Map$Entry}. */
    String internal(TypeElement e) {
        return elements.getBinaryName(e).toString().replace('.', '/');
    }

    static boolean captured(TypeVariable v) {
        return v.asElement().getSimpleName().contentEquals("<captured wildcard>");
    }

    String of(TypeMirror t) {
        if (t == null) {
            return null;
        }
        StringBuilder b = new StringBuilder();
        write(b, t, 0);
        return b.toString();
    }

    private void write(StringBuilder b, TypeMirror t, int depth) {
        if (depth > 24) {
            b.append("...");
            return;
        }
        TypeKind k = t.getKind();
        switch (k) {
            case BOOLEAN, BYTE, SHORT, CHAR, INT, LONG, FLOAT, DOUBLE -> b.append(k.name().toLowerCase());
            case VOID -> b.append("void");
            case NULL -> b.append("null");
            case NONE -> b.append("none");
            case ERROR -> b.append("<error>");
            case PACKAGE -> b.append("package");
            case ARRAY -> {
                write(b, ((ArrayType) t).getComponentType(), depth + 1);
                b.append("[]");
            }
            case DECLARED -> {
                DeclaredType d = (DeclaredType) t;
                TypeElement e = (TypeElement) d.asElement();
                TypeMirror outer = d.getEnclosingType();
                if (outer.getKind() == TypeKind.DECLARED && !((DeclaredType) outer).getTypeArguments().isEmpty()
                        && e.getNestingKind() == NestingKind.MEMBER) {
                    write(b, outer, depth + 1);
                    b.append('.').append(e.getSimpleName());
                    member(e);
                } else {
                    b.append(name(e));
                }
                List<? extends TypeMirror> args = d.getTypeArguments();
                if (!args.isEmpty()) {
                    b.append('<');
                    for (int i = 0; i < args.size(); i++) {
                        if (i > 0) {
                            b.append(',');
                        }
                        write(b, args.get(i), depth + 1);
                    }
                    b.append('>');
                }
            }
            case TYPEVAR -> {
                TypeVariable v = (TypeVariable) t;
                if (captured(v)) {
                    b.append("capture");
                    // a capture's bound can name the capture itself (E extends Comparable<E>): write it once
                    for (TypeMirror open : printing) {
                        if (open == v) {
                            return;
                        }
                    }
                    printing.push(v);
                    TypeMirror lower = v.getLowerBound();
                    if (lower != null && lower.getKind() != TypeKind.NULL && lower.getKind() != TypeKind.NONE) {
                        b.append(" super ");
                        write(b, lower, depth + 1);
                    } else {
                        TypeMirror upper = v.getUpperBound();
                        if (upper != null && !isObject(upper)) {
                            b.append(" extends ");
                            write(b, upper, depth + 1);
                        }
                    }
                    printing.pop();
                } else {
                    b.append(v.asElement().getSimpleName());
                }
            }
            case WILDCARD -> {
                WildcardType w = (WildcardType) t;
                b.append('?');
                if (w.getExtendsBound() != null) {
                    b.append(" extends ");
                    write(b, w.getExtendsBound(), depth + 1);
                } else if (w.getSuperBound() != null) {
                    b.append(" super ");
                    write(b, w.getSuperBound(), depth + 1);
                }
            }
            case INTERSECTION -> {
                List<? extends TypeMirror> bounds = ((IntersectionType) t).getBounds();
                for (int i = 0; i < bounds.size(); i++) {
                    if (i > 0) {
                        b.append('&');
                    }
                    write(b, bounds.get(i), depth + 1);
                }
            }
            case UNION -> {
                List<? extends TypeMirror> alts = ((UnionType) t).getAlternatives();
                for (int i = 0; i < alts.size(); i++) {
                    if (i > 0) {
                        b.append('|');
                    }
                    write(b, alts.get(i), depth + 1);
                }
            }
            case EXECUTABLE -> {
                ExecutableType e = (ExecutableType) t;
                b.append('(');
                List<? extends TypeMirror> ps = e.getParameterTypes();
                for (int i = 0; i < ps.size(); i++) {
                    if (i > 0) {
                        b.append(',');
                    }
                    write(b, ps.get(i), depth + 1);
                }
                b.append(')');
                write(b, e.getReturnType(), depth + 1);
            }
            default -> b.append(k.name().toLowerCase());
        }
    }

    boolean isObject(TypeMirror t) {
        return t.getKind() == TypeKind.DECLARED
                && ((TypeElement) ((DeclaredType) t).asElement()).getQualifiedName().contentEquals("java.lang.Object");
    }

    /** The erasure's source spelling: {@code java.lang.Object}, {@code int[]}. */
    String erased(TypeMirror t) {
        return of(erase(t));
    }

    TypeMirror erase(TypeMirror t) {
        if (t.getKind() == TypeKind.NONE || t.getKind() == TypeKind.VOID || t.getKind().isPrimitive()
                || t.getKind() == TypeKind.ERROR || t.getKind() == TypeKind.NULL) {
            return t;
        }
        try {
            return types.erasure(t);
        } catch (IllegalArgumentException e) {
            return t;
        }
    }

    /** The JVM field descriptor of the type's erasure. */
    String descriptor(TypeMirror t) {
        t = erase(t);
        switch (t.getKind()) {
            case BOOLEAN: return "Z";
            case BYTE: return "B";
            case SHORT: return "S";
            case CHAR: return "C";
            case INT: return "I";
            case LONG: return "J";
            case FLOAT: return "F";
            case DOUBLE: return "D";
            case VOID: return "V";
            case ARRAY: return "[" + descriptor(((ArrayType) t).getComponentType());
            case DECLARED: return "L" + internal((TypeElement) ((DeclaredType) t).asElement()) + ";";
            case TYPEVAR: return descriptor(((TypeVariable) t).getUpperBound());
            case INTERSECTION: return descriptor(((IntersectionType) t).getBounds().get(0));
            default: return "?";
        }
    }

    /** The JVM method descriptor of the declaration's erasure (no synthetic outer-instance parameters). */
    String descriptor(ExecutableElement m) {
        StringBuilder b = new StringBuilder("(");
        for (VariableElement p : m.getParameters()) {
            b.append(descriptor(p.asType()));
        }
        b.append(')');
        b.append(m.getKind() == ElementKind.CONSTRUCTOR ? "V" : descriptor(m.getReturnType()));
        return b.toString();
    }

    /** The declaration's generic signature: {@code <T extends java.lang.Comparable<? super T>>(T[])void}. */
    String signature(ExecutableElement m) {
        StringBuilder b = new StringBuilder();
        typeParams(b, m.getTypeParameters());
        b.append('(');
        List<? extends VariableElement> ps = m.getParameters();
        for (int i = 0; i < ps.size(); i++) {
            if (i > 0) {
                b.append(',');
            }
            b.append(of(ps.get(i).asType()));
        }
        b.append(')');
        b.append(m.getKind() == ElementKind.CONSTRUCTOR ? "void" : of(m.getReturnType()));
        return b.toString();
    }

    void typeParams(StringBuilder b, List<? extends TypeParameterElement> tps) {
        if (tps.isEmpty()) {
            return;
        }
        b.append('<');
        for (int i = 0; i < tps.size(); i++) {
            if (i > 0) {
                b.append(',');
            }
            TypeParameterElement tp = tps.get(i);
            b.append(tp.getSimpleName());
            StringJoiner bounds = new StringJoiner("&");
            for (TypeMirror bound : tp.getBounds()) {
                if (!isObject(bound)) {
                    bounds.add(of(bound));
                }
            }
            if (bounds.length() > 0) {
                b.append(" extends ").append(bounds);
            }
        }
        b.append('>');
    }

    List<Object> typeParamList(List<? extends TypeParameterElement> tps) {
        List<Object> out = new ArrayList<>();
        for (TypeParameterElement tp : tps) {
            List<Object> bounds = new ArrayList<>();
            for (TypeMirror bound : tp.getBounds()) {
                bounds.add(of(bound));
            }
            out.add(Json.obj().put("name", tp.getSimpleName().toString()).list("bounds", bounds));
        }
        return out;
    }

    /** The owner of a member as the schema names it: the enclosing type's name. */
    String owner(Element member) {
        Element e = member.getEnclosingElement();
        while (e != null && !(e instanceof TypeElement)) {
            e = e.getEnclosingElement();
        }
        return e == null ? "" : name((TypeElement) e);
    }

    /**
     * Solves the method's own type variables by matching its declared types against the instantiated ones (the
     * result of inference), in declaration order. Variables that appear in no matched position stay unsolved.
     */
    void solve(TypeMirror declared, TypeMirror actual, ExecutableElement m, Map<String, String> out, int depth) {
        if (declared == null || actual == null || depth > 16) {
            return;
        }
        switch (declared.getKind()) {
            case TYPEVAR -> {
                Element owner = ((TypeVariable) declared).asElement().getEnclosingElement();
                String n = ((TypeVariable) declared).asElement().getSimpleName().toString();
                if (owner != null && owner.equals(m) && !out.containsKey(n)) {
                    out.put(n, of(actual));
                }
            }
            case ARRAY -> {
                if (actual.getKind() == TypeKind.ARRAY) {
                    solve(((ArrayType) declared).getComponentType(), ((ArrayType) actual).getComponentType(), m,
                            out, depth + 1);
                }
            }
            case DECLARED -> {
                if (actual.getKind() == TypeKind.DECLARED) {
                    List<? extends TypeMirror> d = ((DeclaredType) declared).getTypeArguments();
                    List<? extends TypeMirror> a = ((DeclaredType) actual).getTypeArguments();
                    if (d.size() == a.size()) {
                        for (int i = 0; i < d.size(); i++) {
                            solve(d.get(i), a.get(i), m, out, depth + 1);
                        }
                    }
                }
            }
            case WILDCARD -> {
                WildcardType w = (WildcardType) declared;
                if (actual.getKind() == TypeKind.WILDCARD) {
                    WildcardType x = (WildcardType) actual;
                    solve(w.getExtendsBound(), x.getExtendsBound(), m, out, depth + 1);
                    solve(w.getSuperBound(), x.getSuperBound(), m, out, depth + 1);
                }
            }
            default -> {
            }
        }
    }
}
