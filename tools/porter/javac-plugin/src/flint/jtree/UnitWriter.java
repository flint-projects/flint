// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package flint.jtree;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import javax.lang.model.element.Element;
import javax.lang.model.element.ElementKind;
import javax.lang.model.element.ExecutableElement;
import javax.lang.model.element.Modifier;
import javax.lang.model.element.TypeElement;
import javax.lang.model.element.VariableElement;
import javax.lang.model.type.ArrayType;
import javax.lang.model.type.DeclaredType;
import javax.lang.model.type.ExecutableType;
import javax.lang.model.type.IntersectionType;
import javax.lang.model.type.PrimitiveType;
import javax.lang.model.type.TypeKind;
import javax.lang.model.type.TypeMirror;
import javax.lang.model.util.Elements;
import javax.lang.model.util.Types;

import com.sun.source.tree.*;
import com.sun.source.util.SourcePositions;
import com.sun.source.util.TreePath;
import com.sun.source.util.TreePathScanner;
import com.sun.source.util.Trees;

/**
 * Serializes one attributed top-level class (and everything nested in it) as {@code flint.jtree/1}. See
 * docs/spring/phase2/jtree-schema.md for every field.
 */
final class UnitWriter {
    private final Trees trees;
    private final Types types;
    private final Elements elements;
    private final TypeText tt;
    private final CompilationUnitTree unit;
    private final SourcePositions pos;
    private final LineMap lines;
    private final boolean endPositions;
    /** The classes whose bodies enclose the node being written, innermost last. */
    private final Deque<TypeElement> classes = new ArrayDeque<>();
    /** The method or lambda result types a return statement converts to, innermost last. */
    private final Deque<TypeMirror> returns = new ArrayDeque<>();
    int errorTypes;

    /** The binary names of the member types this writer named, by canonical name. */
    Map<String, String> binaries() {
        return tt.binaries;
    }

    UnitWriter(Trees trees, Types types, Elements elements, CompilationUnitTree unit, boolean endPositions) {
        this.trees = trees;
        this.types = types;
        this.elements = elements;
        this.tt = new TypeText(types, elements);
        this.unit = unit;
        this.pos = trees.getSourcePositions();
        this.lines = unit.getLineMap();
        this.endPositions = endPositions;
    }

    // ---- positions ----

    private long start(Tree t) {
        return pos.getStartPosition(unit, t);
    }

    private long end(Tree t) {
        return pos.getEndPosition(unit, t);
    }

    private List<Object> span(Tree t) {
        List<Object> p = Json.list();
        p.add(start(t));
        p.add(end(t));
        return p;
    }

    private Integer line(long offset) {
        return offset < 0 ? null : (int) lines.getLineNumber(offset);
    }

    /** A node javac made up (implicit super(), default constructors, enum members) has no end position. */
    private boolean implicit(Tree t) {
        return endPositions && end(t) < 0;
    }

    private Json.Obj node(String kind, Tree t) {
        Json.Obj o = Json.obj().put("k", kind).put("p", span(t));
        o.flag("implicit", implicit(t));
        return o;
    }

    // ---- symbols ----

    private List<Object> flags(Element e) {
        List<Object> out = Json.list();
        for (Modifier m : Modifier.values()) {
            if (e.getModifiers().contains(m)) {
                out.add(m.toString());
            }
        }
        return out;
    }

    private String ty(TypeMirror t) {
        if (t != null && t.getKind() == TypeKind.ERROR) {
            errorTypes++;
        }
        return tt.of(t);
    }

    /** A reference to a method or constructor symbol. */
    private Json.Obj methodRef(ExecutableElement m) {
        List<Object> params = Json.list();
        for (VariableElement p : m.getParameters()) {
            params.add(tt.erased(p.asType()));
        }
        return Json.obj().put("owner", tt.owner(m)).put("name", m.getSimpleName().toString())
                .put("desc", tt.descriptor(m)).put("params", params)
                .flag("static", m.getModifiers().contains(Modifier.STATIC))
                .flag("varargs", m.isVarArgs())
                .flag("interface", isInterface(m.getEnclosingElement()));
    }

    private static boolean isInterface(Element e) {
        return e != null && (e.getKind() == ElementKind.INTERFACE || e.getKind() == ElementKind.ANNOTATION_TYPE);
    }

    private Json.Obj symbol(Element e) {
        if (e == null) {
            return null;
        }
        Json.Obj o = Json.obj().put("kind", e.getKind().name().toLowerCase());
        switch (e.getKind()) {
            case FIELD, ENUM_CONSTANT -> {
                o.put("owner", tt.owner(e)).put("name", e.getSimpleName().toString())
                        .put("t", ty(e.asType())).put("desc", tt.descriptor(e.asType()))
                        .flag("static", e.getModifiers().contains(Modifier.STATIC))
                        .flag("final", e.getModifiers().contains(Modifier.FINAL));
            }
            case LOCAL_VARIABLE, PARAMETER, EXCEPTION_PARAMETER, RESOURCE_VARIABLE, BINDING_VARIABLE -> {
                o.put("name", e.getSimpleName().toString()).put("t", ty(e.asType()));
                Tree decl = trees.getTree(e);
                if (decl != null && start(decl) >= 0) {
                    o.put("decl", start(decl));
                }
            }
            case CLASS, INTERFACE, ENUM, RECORD, ANNOTATION_TYPE -> o.put("name", tt.name((TypeElement) e));
            case PACKAGE -> o.put("name", e.toString());
            case METHOD, CONSTRUCTOR -> o.put("ref", methodRef((ExecutableElement) e));
            case TYPE_PARAMETER -> o.put("name", e.getSimpleName().toString());
            default -> o.put("name", e.getSimpleName().toString());
        }
        return o;
    }

    private static boolean local(Element e) {
        if (e == null) {
            return false;
        }
        return switch (e.getKind()) {
            case LOCAL_VARIABLE, PARAMETER, EXCEPTION_PARAMETER, RESOURCE_VARIABLE, BINDING_VARIABLE -> true;
            default -> false;
        };
    }

    /**
     * How an unqualified member is reached: "static", "this" (the innermost class has it), or "outer:<class>" (an
     * enclosing class does).
     */
    private String implicitReceiver(Element member) {
        if (member.getModifiers().contains(Modifier.STATIC)) {
            return "static";
        }
        Element owner = member.getEnclosingElement();
        if (!(owner instanceof TypeElement ot)) {
            return null;
        }
        boolean innermost = true;
        for (var it = classes.descendingIterator(); it.hasNext(); ) {
            TypeElement c = it.next();
            if (c.equals(ot) || types.isSubtype(types.erasure(c.asType()), types.erasure(ot.asType()))) {
                return innermost ? "this" : "outer:" + tt.name(c);
            }
            innermost = false;
        }
        return null;
    }

    // ---- conversions (JLS 5) ----

    private static boolean prim(TypeMirror t) {
        return t != null && t.getKind().isPrimitive();
    }

    private TypeMirror unboxed(TypeMirror t) {
        if (t == null || t.getKind() != TypeKind.DECLARED && t.getKind() != TypeKind.TYPEVAR
                && t.getKind() != TypeKind.INTERSECTION) {
            return null;
        }
        try {
            return types.unboxedType(t);
        } catch (IllegalArgumentException e) {
            return null;
        }
    }

    private static int rank(TypeKind k) {
        return switch (k) {
            case BYTE -> 1;
            case SHORT, CHAR -> 2;
            case INT -> 3;
            case LONG -> 4;
            case FLOAT -> 5;
            case DOUBLE -> 6;
            default -> 0;
        };
    }

    private static boolean widens(TypeKind from, TypeKind to) {
        if (from == to) {
            return true;
        }
        if (from == TypeKind.BOOLEAN || to == TypeKind.BOOLEAN || to == TypeKind.CHAR) {
            return false;
        }
        if (from == TypeKind.CHAR) {
            return rank(to) >= 3;
        }
        return rank(from) < rank(to);
    }

    /** The conversions taking an expression of type {@code from} to the context type {@code to}. */
    private List<Object> conversions(TypeMirror from, TypeMirror to) {
        List<Object> out = Json.list();
        if (from == null || to == null || from.getKind() == TypeKind.ERROR || to.getKind() == TypeKind.ERROR
                || to.getKind() == TypeKind.VOID || to.getKind() == TypeKind.NONE
                || from.getKind() == TypeKind.VOID) {
            return out;
        }
        if (prim(from) && prim(to)) {
            if (from.getKind() != to.getKind()) {
                out.add((widens(from.getKind(), to.getKind()) ? "widen:" : "narrow:") + tt.of(to));
            }
        } else if (prim(from)) {
            TypeMirror target = unboxed(to);
            if (target != null && target.getKind() != from.getKind()) {
                // a constant narrowed into a boxed type: Byte b = 1
                out.add((widens(from.getKind(), target.getKind()) ? "widen:" : "narrow:") + tt.of(target));
                from = target;
            }
            out.add("box:" + tt.name(types.boxedClass((PrimitiveType) from)));
        } else if (prim(to)) {
            TypeMirror u = unboxed(from);
            if (u != null) {
                out.add("unbox:" + tt.of(u));
                if (u.getKind() != to.getKind()) {
                    out.add((widens(u.getKind(), to.getKind()) ? "widen:" : "narrow:") + tt.of(to));
                }
            }
        }
        return out;
    }

    /** Writes an expression in a context that converts it to {@code target} (null: no conversion). */
    private Json.Obj expr(TreePath parent, ExpressionTree e, TypeMirror target) {
        if (e == null) {
            return null;
        }
        TreePath path = new TreePath(parent, e);
        Json.Obj o = expression(path, e);
        if (target != null && o != null) {
            TypeMirror t = trees.getTypeMirror(path);
            o.list("conv", conversions(t, target));
        }
        return o;
    }

    private Json.Obj expr(TreePath parent, ExpressionTree e) {
        return expr(parent, e, null);
    }

    private TypeMirror type(TreePath parent, Tree t) {
        return t == null ? null : trees.getTypeMirror(new TreePath(parent, t));
    }

    private TypeMirror primitive(TypeKind k) {
        return types.getPrimitiveType(k);
    }

    /** Unary numeric promotion (JLS 5.6.1) of an operand's type, after unboxing. */
    private TypeMirror unaryPromoted(TypeMirror t) {
        TypeMirror u = prim(t) ? t : unboxed(t);
        if (u == null) {
            return null;
        }
        return switch (u.getKind()) {
            case BYTE, SHORT, CHAR -> primitive(TypeKind.INT);
            default -> u;
        };
    }

    /** Binary numeric promotion (JLS 5.6.2), or null when an operand isn't numeric. */
    private TypeMirror binaryPromoted(TypeMirror a, TypeMirror b) {
        TypeMirror x = prim(a) ? a : unboxed(a), y = prim(b) ? b : unboxed(b);
        if (x == null || y == null || x.getKind() == TypeKind.BOOLEAN || y.getKind() == TypeKind.BOOLEAN) {
            return null;
        }
        if (x.getKind() == TypeKind.DOUBLE || y.getKind() == TypeKind.DOUBLE) {
            return primitive(TypeKind.DOUBLE);
        }
        if (x.getKind() == TypeKind.FLOAT || y.getKind() == TypeKind.FLOAT) {
            return primitive(TypeKind.FLOAT);
        }
        if (x.getKind() == TypeKind.LONG || y.getKind() == TypeKind.LONG) {
            return primitive(TypeKind.LONG);
        }
        return primitive(TypeKind.INT);
    }

    private boolean isString(TypeMirror t) {
        return t != null && t.getKind() == TypeKind.DECLARED
                && ((TypeElement) ((DeclaredType) t).asElement()).getQualifiedName().contentEquals("java.lang.String");
    }

    private boolean isBooleanish(TypeMirror t) {
        if (t == null) {
            return false;
        }
        if (t.getKind() == TypeKind.BOOLEAN) {
            return true;
        }
        TypeMirror u = unboxed(t);
        return u != null && u.getKind() == TypeKind.BOOLEAN;
    }

    // ---- constants ----

    private Object constant(TreePath path, ExpressionTree e) {
        TypeMirror t = trees.getTypeMirror(path);
        if (t == null || !(prim(t) || isString(t))) {
            return null;
        }
        Object v = fold(path, e);
        return v == null ? null : ConstFold.coerce(v, t.getKind());
    }

    private Object fold(TreePath parent, ExpressionTree e) {
        TreePath path = parent.getLeaf() == e ? parent : new TreePath(parent, e);
        TypeMirror t = trees.getTypeMirror(path);
        if (t == null || !(prim(t) || isString(t))) {
            return null;
        }
        Object v = switch (e.getKind()) {
            case INT_LITERAL, LONG_LITERAL, FLOAT_LITERAL, DOUBLE_LITERAL, BOOLEAN_LITERAL, CHAR_LITERAL,
                 STRING_LITERAL -> ((LiteralTree) e).getValue();
            case PARENTHESIZED -> fold(path, ((ParenthesizedTree) e).getExpression());
            case IDENTIFIER, MEMBER_SELECT -> {
                Element s = trees.getElement(path);
                yield s instanceof VariableElement ve && ve.getModifiers().contains(Modifier.FINAL)
                        ? ve.getConstantValue() : null;
            }
            case TYPE_CAST -> {
                TypeCastTree c = (TypeCastTree) e;
                yield fold(path, c.getExpression());
            }
            case CONDITIONAL_EXPRESSION -> {
                ConditionalExpressionTree c = (ConditionalExpressionTree) e;
                Object cond = fold(path, c.getCondition());
                if (!(cond instanceof Boolean b)) {
                    yield null;
                }
                Object a = fold(path, c.getTrueExpression()), f = fold(path, c.getFalseExpression());
                yield a == null || f == null ? null : (b ? a : f);
            }
            case UNARY_MINUS, UNARY_PLUS, BITWISE_COMPLEMENT, LOGICAL_COMPLEMENT -> {
                UnaryTree u = (UnaryTree) e;
                yield ConstFold.unary(unaryOp(e.getKind()), fold(path, u.getExpression()), t.getKind());
            }
            default -> {
                if (e instanceof BinaryTree b) {
                    Object l = fold(path, b.getLeftOperand()), r = fold(path, b.getRightOperand());
                    if (l == null || r == null) {
                        yield null;
                    }
                    TypeMirror lt = type(path, b.getLeftOperand()), rt = type(path, b.getRightOperand());
                    String op = binaryOp(e.getKind());
                    TypeKind operand;
                    if (isString(t)) {
                        operand = TypeKind.DECLARED;
                    } else if (isBooleanish(lt) && isBooleanish(rt)) {
                        operand = TypeKind.BOOLEAN;
                    } else if (op.equals("<<") || op.equals(">>") || op.equals(">>>")) {
                        TypeMirror p = unaryPromoted(lt);
                        operand = p == null ? TypeKind.NONE : p.getKind();
                        l = ConstFold.coerce(l, operand);
                    } else {
                        TypeMirror p = binaryPromoted(lt, rt);
                        operand = p == null ? TypeKind.NONE : p.getKind();
                    }
                    yield ConstFold.binary(op, l, r, operand);
                }
                yield null;
            }
        };
        return v == null ? null : ConstFold.coerce(v, t.getKind());
    }

    // ---- operators ----

    private static String unaryOp(Tree.Kind k) {
        return switch (k) {
            case POSTFIX_INCREMENT -> "post++";
            case POSTFIX_DECREMENT -> "post--";
            case PREFIX_INCREMENT -> "++";
            case PREFIX_DECREMENT -> "--";
            case UNARY_PLUS -> "+";
            case UNARY_MINUS -> "-";
            case BITWISE_COMPLEMENT -> "~";
            case LOGICAL_COMPLEMENT -> "!";
            default -> k.name();
        };
    }

    private static String binaryOp(Tree.Kind k) {
        return switch (k) {
            case MULTIPLY, MULTIPLY_ASSIGNMENT -> "*";
            case DIVIDE, DIVIDE_ASSIGNMENT -> "/";
            case REMAINDER, REMAINDER_ASSIGNMENT -> "%";
            case PLUS, PLUS_ASSIGNMENT -> "+";
            case MINUS, MINUS_ASSIGNMENT -> "-";
            case LEFT_SHIFT, LEFT_SHIFT_ASSIGNMENT -> "<<";
            case RIGHT_SHIFT, RIGHT_SHIFT_ASSIGNMENT -> ">>";
            case UNSIGNED_RIGHT_SHIFT, UNSIGNED_RIGHT_SHIFT_ASSIGNMENT -> ">>>";
            case LESS_THAN -> "<";
            case GREATER_THAN -> ">";
            case LESS_THAN_EQUAL -> "<=";
            case GREATER_THAN_EQUAL -> ">=";
            case EQUAL_TO -> "==";
            case NOT_EQUAL_TO -> "!=";
            case AND, AND_ASSIGNMENT -> "&";
            case XOR, XOR_ASSIGNMENT -> "^";
            case OR, OR_ASSIGNMENT -> "|";
            case CONDITIONAL_AND -> "&&";
            case CONDITIONAL_OR -> "||";
            default -> k.name();
        };
    }

    /**
     * The type each operand of a binary operator converts to, and the operator class: "string" (concatenation),
     * "boolean", "numeric", "shift" or "reference".
     */
    private Object[] operands(String op, TypeMirror result, TypeMirror l, TypeMirror r) {
        if (op.equals("+") && isString(result)) {
            return new Object[] {"string", null, null};
        }
        if (op.equals("&&") || op.equals("||")) {
            TypeMirror b = primitive(TypeKind.BOOLEAN);
            return new Object[] {"boolean", b, b};
        }
        if (op.equals("<<") || op.equals(">>") || op.equals(">>>")) {
            return new Object[] {"shift", unaryPromoted(l), unaryPromoted(r)};
        }
        boolean equality = op.equals("==") || op.equals("!=");
        if (op.equals("&") || op.equals("|") || op.equals("^") || equality) {
            if (isBooleanish(l) && isBooleanish(r) && (!equality || prim(l) || prim(r))) {
                TypeMirror b = primitive(TypeKind.BOOLEAN);
                return new Object[] {"boolean", b, b};
            }
        }
        if (equality && !prim(l) && !prim(r)) {
            return new Object[] {"reference", null, null};
        }
        TypeMirror p = binaryPromoted(l, r);
        return new Object[] {"numeric", p, p};
    }

    /**
     * The operation's type: the operands' promoted type, String for concatenation, and Object for reference
     * equality (javac's operator for {@code ==} and {@code !=} on references compares two Objects).
     */
    private String opType(Object[] kinds) {
        if (kinds[1] != null) {
            return tt.of((TypeMirror) kinds[1]);
        }
        return kinds[0].equals("string") ? "java.lang.String" : "java.lang.Object";
    }

    private List<Object> stringConversion(TypeMirror t) {
        List<Object> out = Json.list();
        if (!isString(t)) {
            out.add("string");
        }
        return out;
    }

    // ---- expressions ----

    private Json.Obj expression(TreePath path, ExpressionTree e) {
        TypeMirror t = trees.getTypeMirror(path);
        Json.Obj o;
        switch (e.getKind()) {
            case INT_LITERAL, LONG_LITERAL, FLOAT_LITERAL, DOUBLE_LITERAL, BOOLEAN_LITERAL, CHAR_LITERAL,
                 STRING_LITERAL, NULL_LITERAL -> {
                o = node("literal", e);
                o.put("lit", e.getKind() == Tree.Kind.NULL_LITERAL ? "null"
                        : e.getKind().name().substring(0, e.getKind().name().indexOf('_')).toLowerCase());
            }
            case PARENTHESIZED -> {
                o = node("parens", e);
                o.put("x", expr(path, ((ParenthesizedTree) e).getExpression()));
            }
            case IDENTIFIER -> {
                IdentifierTree id = (IdentifierTree) e;
                String name = id.getName().toString();
                Element s = trees.getElement(path);
                if (name.equals("this") || name.equals("super")) {
                    o = node(name, e);
                } else {
                    o = node("ident", e).put("name", name).put("n", start(e)).put("sym", symbol(s));
                    if (s != null && (s.getKind() == ElementKind.FIELD || s.getKind() == ElementKind.ENUM_CONSTANT)) {
                        o.put("via", implicitReceiver(s));
                    }
                }
            }
            case MEMBER_SELECT -> {
                MemberSelectTree ms = (MemberSelectTree) e;
                String name = ms.getIdentifier().toString();
                Element s = trees.getElement(path);
                o = node("select", e).put("name", name).put("n", end(e) < 0 ? null : end(e) - name.length())
                        .put("x", expr(path, ms.getExpression())).put("sym", symbol(s));
            }
            case METHOD_INVOCATION -> o = call(path, (MethodInvocationTree) e, t);
            case NEW_CLASS -> o = newClass(path, (NewClassTree) e, t);
            case NEW_ARRAY -> {
                NewArrayTree na = (NewArrayTree) e;
                o = node("new_array", e);
                TypeMirror comp = t != null && t.getKind() == TypeKind.ARRAY ? ((ArrayType) t).getComponentType() : null;
                List<Object> dims = Json.list();
                for (ExpressionTree d : na.getDimensions()) {
                    dims.add(expr(path, d, primitive(TypeKind.INT)));
                }
                o.list("dims", dims);
                if (na.getInitializers() != null) {
                    List<Object> init = Json.list();
                    for (ExpressionTree x : na.getInitializers()) {
                        init.add(expr(path, x, comp));
                    }
                    o.put("elems", init);
                }
            }
            case LAMBDA_EXPRESSION -> o = lambda(path, (LambdaExpressionTree) e, t);
            case MEMBER_REFERENCE -> o = reference(path, (MemberReferenceTree) e, t);
            case ASSIGNMENT -> {
                AssignmentTree a = (AssignmentTree) e;
                o = node("assign", e);
                TypeMirror lt = type(path, a.getVariable());
                o.put("lhs", expr(path, a.getVariable())).put("rhs", expr(path, a.getExpression(), lt));
            }
            case CONDITIONAL_EXPRESSION -> {
                ConditionalExpressionTree c = (ConditionalExpressionTree) e;
                o = node("cond", e);
                o.put("c", expr(path, c.getCondition(), primitive(TypeKind.BOOLEAN)))
                        .put("a", expr(path, c.getTrueExpression(), t))
                        .put("b", expr(path, c.getFalseExpression(), t));
            }
            case INSTANCE_OF -> {
                InstanceOfTree io = (InstanceOfTree) e;
                o = node("instanceof", e).put("x", expr(path, io.getExpression()));
                Tree pattern = io.getPattern();
                if (pattern != null) {
                    o.put("pattern", pattern(path, pattern));
                } else {
                    o.put("type", ty(type(path, io.getType())));
                }
            }
            case TYPE_CAST -> {
                TypeCastTree c = (TypeCastTree) e;
                TypeMirror from = type(path, c.getExpression());
                o = node("cast", e).put("n", nameOffset(c.getType())).put("type", ty(type(path, c.getType())))
                        .put("cast", castKind(from, t))
                        .put("x", expr(path, c.getExpression()));
            }
            case ARRAY_ACCESS -> {
                ArrayAccessTree a = (ArrayAccessTree) e;
                o = node("index", e).put("a", expr(path, a.getExpression()))
                        .put("i", expr(path, a.getIndex(), primitive(TypeKind.INT)));
            }
            case SWITCH_EXPRESSION -> {
                SwitchExpressionTree s = (SwitchExpressionTree) e;
                o = node("switch_expr", e);
                switchBody(path, o, s.getExpression(), s.getCases(), t);
            }
            case POSTFIX_INCREMENT, POSTFIX_DECREMENT, PREFIX_INCREMENT, PREFIX_DECREMENT -> {
                UnaryTree u = (UnaryTree) e;
                o = node("unary", e).put("op", unaryOp(e.getKind())).put("x", expr(path, u.getExpression()));
                TypeMirror xt = type(path, u.getExpression());
                if (!prim(xt) && unboxed(xt) != null) {
                    o.list("conv", List.of("unbox:" + tt.of(unboxed(xt)), "box:" + tt.of(xt)));
                }
            }
            case UNARY_PLUS, UNARY_MINUS, BITWISE_COMPLEMENT, LOGICAL_COMPLEMENT -> {
                UnaryTree u = (UnaryTree) e;
                TypeMirror xt = type(path, u.getExpression());
                TypeMirror target = e.getKind() == Tree.Kind.LOGICAL_COMPLEMENT ? primitive(TypeKind.BOOLEAN)
                        : unaryPromoted(xt);
                o = node("unary", e).put("op", unaryOp(e.getKind())).put("x", expr(path, u.getExpression(), target));
            }
            case ERRONEOUS -> {
                o = node("error", e);
                errorTypes++;
            }
            case ARRAY_TYPE, PARAMETERIZED_TYPE, PRIMITIVE_TYPE, UNION_TYPE, INTERSECTION_TYPE, ANNOTATED_TYPE ->
                o = node("type", e);
            default -> {
                if (e instanceof CompoundAssignmentTree ca) {
                    String op = binaryOp(e.getKind());
                    TypeMirror lt = type(path, ca.getVariable()), rt = type(path, ca.getExpression());
                    Object[] kinds = operands(op, isString(lt) ? lt : null, lt, rt);
                    o = node("compound", e).put("op", op).put("opClass", (String) kinds[0])
                            .put("lhs", expr(path, ca.getVariable()));
                    Json.Obj rhs;
                    if (kinds[0].equals("string")) {
                        rhs = expr(path, ca.getExpression());
                        if (rhs != null) {
                            rhs.list("conv", stringConversion(rt));
                        }
                    } else {
                        rhs = expr(path, ca.getExpression(), (TypeMirror) kinds[2]);
                    }
                    o.put("rhs", rhs);
                    if (kinds[1] != null) {
                        TypeMirror operand = (TypeMirror) kinds[1];
                        o.put("opType", tt.of(operand));
                        // the implicit (T) cast back to the variable's type (JLS 15.26.2), and the variable's own
                        // unboxing as an operand
                        List<Object> conv = conversions(lt, operand);
                        conv.addAll(conversions(operand, lt));
                        o.list("conv", conv);
                    } else {
                        o.put("opType", opType(kinds)); // string concatenation
                    }
                } else if (e instanceof BinaryTree b) {
                    String op = binaryOp(e.getKind());
                    TypeMirror lt = type(path, b.getLeftOperand()), rt = type(path, b.getRightOperand());
                    Object[] kinds = operands(op, t, lt, rt);
                    o = node("binary", e).put("op", op).put("opClass", (String) kinds[0])
                            .put("opType", opType(kinds));
                    Json.Obj l, r;
                    if (kinds[0].equals("string")) {
                        l = expr(path, b.getLeftOperand());
                        r = expr(path, b.getRightOperand());
                        if (l != null) {
                            l.list("conv", stringConversion(lt));
                        }
                        if (r != null) {
                            r.list("conv", stringConversion(rt));
                        }
                    } else {
                        l = expr(path, b.getLeftOperand(), (TypeMirror) kinds[1]);
                        r = expr(path, b.getRightOperand(), (TypeMirror) kinds[2]);
                    }
                    o.put("l", l).put("r", r);
                } else {
                    o = node(e.getKind().name().toLowerCase(), e);
                }
            }
        }
        o.put("t", ty(t));
        Object c = constant(path, e);
        if (c != null) {
            o.put("const", ConstFold.text(c));
        }
        return o;
    }

    private String castKind(TypeMirror from, TypeMirror to) {
        if (from == null || to == null || from.getKind() == TypeKind.ERROR || to.getKind() == TypeKind.ERROR) {
            return null;
        }
        if (prim(from) && prim(to)) {
            return from.getKind() == to.getKind() ? "identity"
                    : widens(from.getKind(), to.getKind()) ? "widen" : "narrow";
        }
        if (prim(from)) {
            return "box";
        }
        if (prim(to)) {
            return "unbox";
        }
        if (types.isSameType(from, to)) {
            return "identity";
        }
        if (from.getKind() == TypeKind.NULL || types.isSubtype(from, to)) {
            return "upcast";
        }
        if (types.isSubtype(types.erasure(from), types.erasure(to))) {
            return "unchecked";
        }
        return "downcast";
    }

    /** The parameter types an argument list converts to, after inference. */
    private List<TypeMirror> paramTypes(ExecutableElement m, TypeMirror instantiated) {
        List<TypeMirror> out = new ArrayList<>();
        if (instantiated instanceof ExecutableType et && et.getParameterTypes().size() == m.getParameters().size()) {
            out.addAll(et.getParameterTypes());
        } else {
            for (VariableElement p : m.getParameters()) {
                out.add(p.asType());
            }
        }
        return out;
    }

    /** Whether a call to a varargs method passes its trailing arguments as the array's elements. */
    private boolean varargsCall(ExecutableElement m, List<TypeMirror> params, List<? extends ExpressionTree> args,
            TreePath path) {
        if (m == null || !m.isVarArgs()) {
            return false;
        }
        if (args.size() != params.size()) {
            return true;
        }
        TypeMirror last = type(path, args.get(args.size() - 1));
        TypeMirror param = params.get(params.size() - 1);
        if (last == null || last.getKind() == TypeKind.ERROR) {
            return false;
        }
        return !types.isAssignable(last, types.erasure(param));
    }

    private List<Object> arguments(TreePath path, List<? extends ExpressionTree> args, ExecutableElement m,
            List<TypeMirror> params, boolean varargs) {
        List<Object> out = Json.list();
        for (int i = 0; i < args.size(); i++) {
            TypeMirror target = null;
            if (m != null && !params.isEmpty()) {
                if (varargs && i >= params.size() - 1) {
                    TypeMirror last = params.get(params.size() - 1);
                    target = last.getKind() == TypeKind.ARRAY ? ((ArrayType) last).getComponentType() : null;
                } else if (i < params.size()) {
                    target = params.get(i);
                }
            }
            out.add(expr(path, args.get(i), target));
        }
        return out;
    }

    private Map<String, String> inferred(ExecutableElement m, TypeMirror instantiated, TypeMirror result,
            List<? extends Tree> explicit, TreePath path) {
        Map<String, String> out = new LinkedHashMap<>();
        if (m == null || m.getTypeParameters().isEmpty()) {
            return out;
        }
        if (!explicit.isEmpty() && explicit.size() == m.getTypeParameters().size()) {
            for (int i = 0; i < explicit.size(); i++) {
                out.put(m.getTypeParameters().get(i).getSimpleName().toString(), ty(type(path, explicit.get(i))));
            }
            return out;
        }
        if (instantiated instanceof ExecutableType et) {
            List<? extends VariableElement> ps = m.getParameters();
            for (int i = 0; i < ps.size() && i < et.getParameterTypes().size(); i++) {
                tt.solve(ps.get(i).asType(), et.getParameterTypes().get(i), m, out, 0);
            }
            tt.solve(m.getReturnType(), et.getReturnType(), m, out, 0);
        }
        Map<String, String> ordered = new LinkedHashMap<>();
        m.getTypeParameters().forEach(tp -> {
            String n = tp.getSimpleName().toString();
            if (out.containsKey(n)) {
                ordered.put(n, out.get(n));
            }
        });
        return ordered;
    }

    private static Json.Obj map(Map<String, String> m) {
        if (m.isEmpty()) {
            return null;
        }
        Json.Obj o = Json.obj();
        m.forEach(o::put);
        return o;
    }

    private Json.Obj call(TreePath path, MethodInvocationTree c, TypeMirror t) {
        Json.Obj o = node("call", c);
        ExpressionTree sel = c.getMethodSelect();
        TreePath selPath = new TreePath(path, sel);
        Element s = trees.getElement(selPath);
        ExecutableElement m = s instanceof ExecutableElement x ? x : null;
        TypeMirror instantiated = trees.getTypeMirror(selPath);
        String name;
        String dispatch = null;
        if (sel instanceof MemberSelectTree ms) {
            name = ms.getIdentifier().toString();
            o.put("n", end(sel) < 0 ? null : end(sel) - name.length());
            ExpressionTree q = ms.getExpression();
            o.put("recv", expr(selPath, q));
            String qs = q.toString();
            if (qs.equals("super") || qs.endsWith(".super")) {
                dispatch = "super";
            }
        } else {
            name = ((IdentifierTree) sel).getName().toString();
            o.put("n", start(sel));
            if (name.equals("this") || name.equals("super")) {
                dispatch = "special";
                o.put("ctorCall", name);
            } else if (m != null) {
                o.put("via", implicitReceiver(m));
            }
        }
        o.put("name", name);
        if (m != null) {
            if (dispatch == null) {
                if (m.getModifiers().contains(Modifier.STATIC)) {
                    dispatch = "static";
                } else if (m.getModifiers().contains(Modifier.PRIVATE)) {
                    dispatch = "special";
                } else if (isInterface(m.getEnclosingElement())) {
                    dispatch = "interface";
                } else {
                    dispatch = "virtual";
                }
            }
            List<TypeMirror> params = paramTypes(m, instantiated);
            boolean varargs = varargsCall(m, params, c.getArguments(), path);
            o.put("callee", methodRef(m)).put("dispatch", dispatch).flag("varargs", varargs);
            if (instantiated instanceof ExecutableType) {
                o.put("itype", ty(instantiated));
            }
            List<Object> explicit = Json.list();
            for (Tree ta : c.getTypeArguments()) {
                explicit.add(ty(type(path, ta)));
            }
            o.list("typeArgs", explicit);
            o.put("inferred", map(inferred(m, instantiated, t, c.getTypeArguments(), path)));
            o.list("args", arguments(path, c.getArguments(), m, params, varargs));
        } else {
            List<Object> args = Json.list();
            for (ExpressionTree a : c.getArguments()) {
                args.add(expr(path, a));
            }
            o.list("args", args);
        }
        return o;
    }

    private long nameOffset(Tree clazz) {
        if (clazz instanceof ParameterizedTypeTree p) {
            return nameOffset(p.getType());
        }
        if (clazz instanceof AnnotatedTypeTree a) {
            return nameOffset(a.getUnderlyingType());
        }
        if (clazz instanceof MemberSelectTree ms) {
            long e = end(ms);
            return e < 0 ? -1 : e - ms.getIdentifier().length();
        }
        return start(clazz);
    }

    private Json.Obj newClass(TreePath path, NewClassTree n, TypeMirror t) {
        Json.Obj o = node("new", n).put("n", nameOffset(n.getIdentifier()));
        Element s = trees.getElement(path);
        ExecutableElement ctor = s instanceof ExecutableElement x ? x : null;
        if (n.getEnclosingExpression() != null) {
            o.put("outer", expr(path, n.getEnclosingExpression()));
        }
        // the class instantiated: an anonymous class's direct supertype
        TypeMirror created = t;
        if (n.getClassBody() != null) {
            created = type(path, n.getIdentifier());
        }
        o.put("class", ty(created));
        if (ctor != null && n.getClassBody() != null) {
            // javac's anonymous constructor forwards to the supertype's: report that one
            ExecutableElement sup = superConstructor(ctor, created);
            if (sup != null) {
                ctor = sup;
            }
        }
        if (ctor != null) {
            TypeMirror instantiated = null;
            if (created != null && created.getKind() == TypeKind.DECLARED
                    && ctor.getEnclosingElement().equals(((DeclaredType) created).asElement())) {
                try {
                    instantiated = types.asMemberOf((DeclaredType) created, ctor);
                } catch (IllegalArgumentException e) {
                    instantiated = null;
                }
            }
            List<TypeMirror> params = paramTypes(ctor, instantiated);
            boolean varargs = varargsCall(ctor, params, n.getArguments(), path);
            o.put("callee", methodRef(ctor)).put("dispatch", "special").flag("varargs", varargs);
            o.list("args", arguments(path, n.getArguments(), ctor, params, varargs));
        } else {
            List<Object> args = Json.list();
            for (ExpressionTree a : n.getArguments()) {
                args.add(expr(path, a));
            }
            o.list("args", args);
        }
        if (n.getClassBody() != null) {
            TreePath bodyPath = new TreePath(path, n.getClassBody());
            Element anon = trees.getElement(bodyPath);
            if (anon instanceof TypeElement te) {
                o.put("body", classDecl(bodyPath, n.getClassBody(), te));
            }
        }
        return o;
    }

    /** The supertype constructor an anonymous class's constructor calls: same arity, by parameter erasure. */
    private ExecutableElement superConstructor(ExecutableElement anonCtor, TypeMirror created) {
        if (created == null || created.getKind() != TypeKind.DECLARED) {
            return null;
        }
        TypeElement sup = (TypeElement) ((DeclaredType) created).asElement();
        if (sup.getKind() == ElementKind.INTERFACE) {
            return null;
        }
        List<? extends VariableElement> ps = anonCtor.getParameters();
        ExecutableElement found = null;
        for (Element e : sup.getEnclosedElements()) {
            if (e.getKind() != ElementKind.CONSTRUCTOR) {
                continue;
            }
            ExecutableElement c = (ExecutableElement) e;
            List<? extends VariableElement> cs = c.getParameters();
            if (cs.size() != ps.size()) {
                continue;
            }
            boolean same = true;
            for (int i = 0; i < cs.size() && same; i++) {
                same = types.isSameType(types.erasure(cs.get(i).asType()), types.erasure(ps.get(i).asType()));
            }
            if (same) {
                found = c;
            }
        }
        return found;
    }

    /** The single abstract method of a functional interface type. */
    private ExecutableElement functionalMethod(TypeMirror t) {
        if (t == null) {
            return null;
        }
        if (t.getKind() == TypeKind.INTERSECTION) {
            for (TypeMirror b : ((IntersectionType) t).getBounds()) {
                ExecutableElement m = functionalMethod(b);
                if (m != null) {
                    return m;
                }
            }
            return null;
        }
        if (t.getKind() != TypeKind.DECLARED) {
            return null;
        }
        TypeElement te = (TypeElement) ((DeclaredType) t).asElement();
        if (te.getKind() != ElementKind.INTERFACE) {
            return null;
        }
        ExecutableElement found = null;
        for (Element e : elements.getAllMembers(te)) {
            if (e.getKind() != ElementKind.METHOD || !e.getModifiers().contains(Modifier.ABSTRACT)) {
                continue;
            }
            ExecutableElement m = (ExecutableElement) e;
            if (objectMethod(m)) {
                continue;
            }
            if (found == null || isSubInterface(m.getEnclosingElement(), found.getEnclosingElement())) {
                found = m;
            }
        }
        return found;
    }

    private boolean isSubInterface(Element a, Element b) {
        return a instanceof TypeElement x && b instanceof TypeElement y && !x.equals(y)
                && types.isSubtype(types.erasure(x.asType()), types.erasure(y.asType()));
    }

    private boolean objectMethod(ExecutableElement m) {
        String n = m.getSimpleName().toString();
        int arity = m.getParameters().size();
        if (n.equals("equals") && arity == 1) {
            return tt.isObject(m.getParameters().get(0).asType());
        }
        return (n.equals("hashCode") || n.equals("toString")) && arity == 0;
    }

    private Json.Obj functional(TypeMirror target, ExecutableElement sam) {
        if (sam == null) {
            return null;
        }
        Json.Obj o = Json.obj().put("iface", ty(target)).put("method", methodRef(sam));
        if (target.getKind() == TypeKind.DECLARED) {
            try {
                o.put("mtype", ty(types.asMemberOf((DeclaredType) target, sam)));
            } catch (IllegalArgumentException e) {
                // a wildcard-parameterized target javac reads through its function type; mtype stays absent
            }
        }
        return o;
    }

    private TypeMirror samReturn(TypeMirror target, ExecutableElement sam) {
        if (sam == null) {
            return null;
        }
        if (target.getKind() == TypeKind.DECLARED) {
            try {
                return ((ExecutableType) types.asMemberOf((DeclaredType) target, sam)).getReturnType();
            } catch (IllegalArgumentException e) {
                return sam.getReturnType();
            }
        }
        return sam.getReturnType();
    }

    private Json.Obj lambda(TreePath path, LambdaExpressionTree l, TypeMirror t) {
        Json.Obj o = node("lambda", l);
        ExecutableElement sam = functionalMethod(t);
        o.put("fn", functional(t, sam));
        List<Object> params = Json.list();
        for (VariableTree p : l.getParameters()) {
            params.add(variable(path, p, false));
        }
        o.put("params", params);
        o.put("bodyKind", l.getBodyKind().name().toLowerCase());
        TypeMirror ret = t == null ? null : samReturn(t, sam);
        Captures cap = captures(path, l);
        returns.push(ret == null ? types.getNoType(TypeKind.NONE) : ret);
        try {
            if (l.getBodyKind() == LambdaExpressionTree.BodyKind.EXPRESSION) {
                o.put("body", expr(path, (ExpressionTree) l.getBody(),
                        ret != null && ret.getKind() != TypeKind.VOID ? ret : null));
            } else {
                o.put("body", statement(path, (StatementTree) l.getBody()));
            }
        } finally {
            returns.pop();
        }
        cap.write(o);
        return o;
    }

    private Json.Obj reference(TreePath path, MemberReferenceTree r, TypeMirror t) {
        Json.Obj o = node("mref", r).put("name", r.getName().toString());
        ExecutableElement sam = functionalMethod(t);
        o.put("fn", functional(t, sam));
        Element target = trees.getElement(path);
        ExpressionTree q = r.getQualifierExpression();
        TreePath qp = new TreePath(path, q);
        Element qe = trees.getElement(qp);
        String kind;
        if (r.getMode() == MemberReferenceTree.ReferenceMode.NEW) {
            kind = q.getKind() == Tree.Kind.ARRAY_TYPE ? "array_ctor" : "ctor";
        } else if (q.toString().equals("super") || q.toString().endsWith(".super")) {
            kind = "super";
        } else if (target != null && target.getModifiers().contains(Modifier.STATIC)) {
            kind = "static";
        } else if (qe instanceof TypeElement || q.getKind() == Tree.Kind.PARAMETERIZED_TYPE
                || q.getKind() == Tree.Kind.ARRAY_TYPE) {
            kind = "unbound";
        } else {
            kind = "bound";
        }
        o.put("kind", kind);
        if (target instanceof ExecutableElement m) {
            o.put("target", methodRef(m));
        }
        if (kind.equals("bound") || kind.equals("super")) {
            o.put("recv", expr(path, q));
        } else {
            o.put("qualifier", ty(trees.getTypeMirror(qp)));
        }
        if (r.getTypeArguments() != null && !r.getTypeArguments().isEmpty()) {
            List<Object> explicit = Json.list();
            for (Tree ta : r.getTypeArguments()) {
                explicit.add(ty(type(path, ta)));
            }
            o.put("typeArgs", explicit);
        }
        return o;
    }

    // ---- captures ----

    private final class Captures extends TreePathScanner<Void, Void> {
        final Set<Element> declared = new HashSet<>();
        final Set<Element> used = new LinkedHashSet<>();
        boolean usesThis;
        final Tree root;

        Captures(Tree root) {
            this.root = root;
        }

        @Override
        public Void visitVariable(VariableTree node, Void v) {
            Element e = trees.getElement(getCurrentPath());
            if (e != null) {
                declared.add(e);
            }
            return super.visitVariable(node, v);
        }

        @Override
        public Void visitBindingPattern(BindingPatternTree node, Void v) {
            return super.visitBindingPattern(node, v);
        }

        @Override
        public Void visitIdentifier(IdentifierTree node, Void v) {
            String n = node.getName().toString();
            if (n.equals("this") || n.equals("super")) {
                usesThis = true;
                return null;
            }
            Element e = trees.getElement(getCurrentPath());
            if (local(e)) {
                used.add(e);
            } else if (e != null && (e.getKind() == ElementKind.FIELD || e.getKind() == ElementKind.METHOD)
                    && !e.getModifiers().contains(Modifier.STATIC) && getCurrentPath().getParentPath() != null) {
                // an unqualified instance member reaches the enclosing object
                usesThis = true;
            }
            return null;
        }

        @Override
        public Void visitMethodInvocation(MethodInvocationTree node, Void v) {
            if (node.getMethodSelect() instanceof IdentifierTree id) {
                Element e = trees.getElement(new TreePath(getCurrentPath(), id));
                if (e != null && !e.getModifiers().contains(Modifier.STATIC)) {
                    usesThis = true;
                }
            }
            return super.visitMethodInvocation(node, v);
        }

        void write(Json.Obj o) {
            List<Object> out = Json.list();
            for (Element e : used) {
                if (!declared.contains(e)) {
                    Json.Obj c = Json.obj().put("name", e.getSimpleName().toString()).put("t", ty(e.asType()));
                    Tree decl = trees.getTree(e);
                    if (decl != null && start(decl) >= 0) {
                        c.put("decl", start(decl));
                    }
                    out.add(c);
                }
            }
            o.list("captures", out);
            o.flag("capturesThis", usesThis);
        }
    }

    private Captures captures(TreePath path, Tree root) {
        Captures c = new Captures(root);
        c.scan(path.getLeaf() == root ? path : new TreePath(path, root), null);
        return c;
    }

    // ---- patterns and switches ----

    private Json.Obj pattern(TreePath parent, Tree p) {
        TreePath path = new TreePath(parent, p);
        if (p instanceof BindingPatternTree b) {
            return node("binding", p).put("var", variable(path, b.getVariable(), false));
        }
        if (p instanceof DeconstructionPatternTree d) {
            Json.Obj o = node("record_pattern", p).put("type", ty(type(path, d.getDeconstructor())));
            List<Object> nested = Json.list();
            for (PatternTree x : d.getNestedPatterns()) {
                nested.add(pattern(path, x));
            }
            return o.put("nested", nested);
        }
        if (p instanceof ExpressionTree e) {
            return expr(parent, e);
        }
        return node(p.getKind().name().toLowerCase(), p);
    }

    private void switchBody(TreePath path, Json.Obj o, ExpressionTree selector, List<? extends CaseTree> cases,
            TypeMirror result) {
        TypeMirror st = type(path, selector);
        TypeMirror target = !prim(st) && unboxed(st) != null ? unboxed(st) : null;
        o.put("x", expr(path, selector, target));
        yields.push(result == null ? types.getNoType(TypeKind.NONE) : result);
        List<Object> out = Json.list();
        for (CaseTree c : cases) {
            TreePath cp = new TreePath(path, c);
            Json.Obj co = node("case", c);
            List<Object> labels = Json.list();
            for (CaseLabelTree l : c.getLabels()) {
                TreePath lp = new TreePath(cp, l);
                if (l instanceof ConstantCaseLabelTree cl) {
                    labels.add(expr(lp, cl.getConstantExpression()));
                } else if (l instanceof PatternCaseLabelTree pl) {
                    labels.add(pattern(lp, pl.getPattern()));
                } else if (l instanceof DefaultCaseLabelTree) {
                    labels.add(node("default", l));
                }
            }
            co.put("labels", labels);
            if (c.getGuard() != null) {
                co.put("guard", expr(cp, c.getGuard(), primitive(TypeKind.BOOLEAN)));
            }
            co.put("arrow", c.getCaseKind() == CaseTree.CaseKind.RULE);
            if (c.getCaseKind() == CaseTree.CaseKind.RULE) {
                Tree body = c.getBody();
                if (body instanceof ExpressionTree be) {
                    co.put("body", expr(cp, be, context(result)));
                } else {
                    co.put("body", statement(cp, (StatementTree) body));
                }
            } else {
                List<Object> stmts = Json.list();
                for (StatementTree s : c.getStatements()) {
                    stmts.add(statement(cp, s));
                }
                co.put("stmts", stmts);
            }
            out.add(co);
        }
        yields.pop();
        o.put("cases", out);
    }

    private final Deque<TypeMirror> yields = new ArrayDeque<>();

    /** A return or yield context type, or null when it converts nothing (void, unknown). */
    private static TypeMirror context(TypeMirror t) {
        return t == null || t.getKind() == TypeKind.VOID || t.getKind() == TypeKind.NONE ? null : t;
    }

    // ---- statements ----

    private List<Object> statements(TreePath path, List<? extends StatementTree> ss) {
        List<Object> out = Json.list();
        for (StatementTree s : ss) {
            out.add(statement(path, s));
        }
        return out;
    }

    private Json.Obj statement(TreePath parent, StatementTree s) {
        if (s == null) {
            return null;
        }
        TreePath path = new TreePath(parent, s);
        switch (s.getKind()) {
            case BLOCK -> {
                return node("block", s).put("stmts", statements(path, ((BlockTree) s).getStatements()));
            }
            case VARIABLE -> {
                return variable(parent, (VariableTree) s, true);
            }
            case EXPRESSION_STATEMENT -> {
                return node("expr", s).put("x", expr(path, ((ExpressionStatementTree) s).getExpression()));
            }
            case IF -> {
                IfTree i = (IfTree) s;
                return node("if", s).put("c", expr(path, i.getCondition(), primitive(TypeKind.BOOLEAN)))
                        .put("then", statement(path, i.getThenStatement()))
                        .put("else", statement(path, i.getElseStatement()));
            }
            case WHILE_LOOP -> {
                WhileLoopTree w = (WhileLoopTree) s;
                return node("while", s).put("c", expr(path, w.getCondition(), primitive(TypeKind.BOOLEAN)))
                        .put("body", statement(path, w.getStatement()));
            }
            case DO_WHILE_LOOP -> {
                DoWhileLoopTree w = (DoWhileLoopTree) s;
                return node("do", s).put("body", statement(path, w.getStatement()))
                        .put("c", expr(path, w.getCondition(), primitive(TypeKind.BOOLEAN)));
            }
            case FOR_LOOP -> {
                ForLoopTree f = (ForLoopTree) s;
                List<Object> update = Json.list();
                for (ExpressionStatementTree u : f.getUpdate()) {
                    update.add(statement(path, u));
                }
                return node("for", s).put("inits", statements(path, f.getInitializer()))
                        .put("c", expr(path, f.getCondition(), primitive(TypeKind.BOOLEAN))).put("update", update)
                        .put("body", statement(path, f.getStatement()));
            }
            case ENHANCED_FOR_LOOP -> {
                EnhancedForLoopTree f = (EnhancedForLoopTree) s;
                TypeMirror xt = type(path, f.getExpression());
                TypeMirror vt = type(path, f.getVariable());
                TypeMirror elem = null;
                if (xt != null && xt.getKind() == TypeKind.ARRAY) {
                    elem = ((ArrayType) xt).getComponentType();
                }
                Json.Obj o = node("foreach", s).put("var", variable(path, f.getVariable(), false))
                        .put("x", expr(path, f.getExpression()))
                        .put("over", xt != null && xt.getKind() == TypeKind.ARRAY ? "array" : "iterable");
                if (elem != null) {
                    o.list("conv", conversions(elem, vt));
                }
                return o.put("body", statement(path, f.getStatement()));
            }
            case LABELED_STATEMENT -> {
                LabeledStatementTree l = (LabeledStatementTree) s;
                return node("labeled", s).put("label", l.getLabel().toString())
                        .put("body", statement(path, l.getStatement()));
            }
            case SWITCH -> {
                SwitchTree sw = (SwitchTree) s;
                Json.Obj o = node("switch", s);
                switchBody(path, o, sw.getExpression(), sw.getCases(), null);
                return o;
            }
            case SYNCHRONIZED -> {
                SynchronizedTree sy = (SynchronizedTree) s;
                return node("sync", s).put("lock", expr(path, sy.getExpression()))
                        .put("body", statement(path, sy.getBlock()));
            }
            case TRY -> {
                TryTree tr = (TryTree) s;
                List<Object> resources = Json.list();
                for (Tree r : tr.getResources()) {
                    if (r instanceof VariableTree v) {
                        resources.add(variable(path, v, true));
                    } else if (r instanceof ExpressionTree e) {
                        resources.add(expr(path, e));
                    }
                }
                List<Object> catches = Json.list();
                for (CatchTree c : tr.getCatches()) {
                    TreePath cp = new TreePath(path, c);
                    catches.add(node("catch", c).put("param", variable(cp, c.getParameter(), false))
                            .put("body", statement(cp, c.getBlock())));
                }
                return node("try", s).list("resources", resources).put("body", statement(path, tr.getBlock()))
                        .list("catches", catches).put("finally", statement(path, tr.getFinallyBlock()));
            }
            case RETURN -> {
                ReturnTree r = (ReturnTree) s;
                TypeMirror target = returns.isEmpty() ? null : returns.peek();
                return node("return", s).put("x", expr(path, r.getExpression(), context(target)));
            }
            case THROW -> {
                return node("throw", s).put("x", expr(path, ((ThrowTree) s).getExpression()));
            }
            case BREAK -> {
                BreakTree b = (BreakTree) s;
                return node("break", s).put("label", b.getLabel() == null ? null : b.getLabel().toString());
            }
            case CONTINUE -> {
                ContinueTree c = (ContinueTree) s;
                return node("continue", s).put("label", c.getLabel() == null ? null : c.getLabel().toString());
            }
            case YIELD -> {
                TypeMirror target = yields.isEmpty() ? null : yields.peek();
                return node("yield", s).put("x", expr(path, ((YieldTree) s).getValue(), context(target)));
            }
            case ASSERT -> {
                AssertTree a = (AssertTree) s;
                return node("assert", s).put("c", expr(path, a.getCondition(), primitive(TypeKind.BOOLEAN)))
                        .put("detail", expr(path, a.getDetail()));
            }
            case EMPTY_STATEMENT -> {
                return node("empty", s);
            }
            case CLASS, INTERFACE, ENUM, RECORD, ANNOTATION_TYPE -> {
                Element e = trees.getElement(path);
                if (e instanceof TypeElement te) {
                    Json.Obj o = node("local_class", s).put("decl", classDecl(path, (ClassTree) s, te));
                    return o;
                }
                return node("local_class", s);
            }
            default -> {
                if (s instanceof ExpressionTree e) {
                    return expr(parent, e);
                }
                return node(s.getKind().name().toLowerCase(), s);
            }
        }
    }

    private Json.Obj variable(TreePath parent, VariableTree v, boolean statement) {
        TreePath path = new TreePath(parent, v);
        Element e = trees.getElement(path);
        TypeMirror t = e != null ? e.asType() : trees.getTypeMirror(path);
        Json.Obj o = node(statement ? "local" : "var", v).put("name", v.getName().toString()).put("t", ty(t));
        if (e != null) {
            o.list("flags", flags(e));
        }
        if (v.getType() == null || (v.getType() != null && end(v.getType()) < 0 && endPositions)) {
            o.flag("inferredType", true);
        }
        if (v.getInitializer() != null) {
            o.put("init", expr(path, v.getInitializer(), t));
        }
        return o;
    }

    // ---- declarations ----

    Json.Obj classDecl(TreePath path, ClassTree c, TypeElement te) {
        classes.addLast(te);
        try {
            long s = start(c);
            Json.Obj o = Json.obj().put("k", te.getKind().name().toLowerCase()).put("name", tt.name(te))
                    .put("binary", tt.internal(te)).put("nesting", te.getNestingKind().name().toLowerCase())
                    .put("line", line(s)).put("p", span(c)).list("flags", flags(te))
                    .list("typeParams", tt.typeParamList(te.getTypeParameters()));
            TypeMirror sup = te.getSuperclass();
            if (sup != null && sup.getKind() != TypeKind.NONE) {
                o.put("super", ty(sup));
            }
            List<Object> ifaces = Json.list();
            for (TypeMirror i : te.getInterfaces()) {
                ifaces.add(ty(i));
            }
            o.list("interfaces", ifaces);
            if (te.getNestingKind() == javax.lang.model.element.NestingKind.ANONYMOUS
                    || te.getNestingKind() == javax.lang.model.element.NestingKind.LOCAL) {
                Captures cap = captures(path, c);
                cap.write(o);
            }
            List<Object> members = Json.list();
            Set<Element> declared = new HashSet<>();
            for (Tree m : c.getMembers()) {
                Json.Obj mo = member(path, m);
                if (mo != null) {
                    members.add(mo);
                    Element e = trees.getElement(new TreePath(path, m));
                    if (e != null) {
                        declared.add(e);
                    }
                }
            }
            // the members javac declares without a tree in the class body (JLS 8.9.3 enum values and valueOf,
            // 8.10.3 record accessors, equals, hashCode and toString), after the source's, in javac's order
            for (Element e : te.getEnclosedElements()) {
                if (e instanceof ExecutableElement x && !declared.contains(x)) {
                    members.add(implicitMethod(x, s));
                }
            }
            o.put("members", members);
            return o;
        } finally {
            classes.removeLast();
        }
    }

    /**
     * A method or constructor javac declares with no tree in the class body: {@code implicit}, {@code origin}
     * {@code mandated} (javax.lang.model's word for an implicitly declared member), at the class's line, with no body.
     */
    private Json.Obj implicitMethod(ExecutableElement x, long classStart) {
        Json.Obj o = Json.obj().put("k", x.getKind() == ElementKind.CONSTRUCTOR ? "ctor" : "method")
                .put("name", x.getSimpleName().toString()).put("line", line(classStart)).flag("implicit", true)
                .put("origin", elements.getOrigin(x) == Elements.Origin.SYNTHETIC ? "synthetic" : "mandated");
        o.list("flags", flags(x)).flag("default", x.isDefault()).flag("varargs", x.isVarArgs())
                .put("desc", tt.descriptor(x)).put("sig", tt.signature(x))
                .list("typeParams", tt.typeParamList(x.getTypeParameters()));
        List<Object> params = Json.list();
        for (VariableElement p : x.getParameters()) {
            params.add(Json.obj().put("k", "var").put("name", p.getSimpleName().toString()).flag("implicit", true)
                    .list("flags", flags(p)).put("t", ty(p.asType())));
        }
        o.list("params", params);
        o.put("ret", x.getKind() == ElementKind.CONSTRUCTOR ? null : ty(x.getReturnType()));
        List<Object> thrown = Json.list();
        for (TypeMirror th : x.getThrownTypes()) {
            thrown.add(ty(th));
        }
        o.list("throws", thrown);
        return o;
    }

    private Json.Obj member(TreePath parent, Tree m) {
        TreePath path = new TreePath(parent, m);
        switch (m.getKind()) {
            case METHOD -> {
                MethodTree mt = (MethodTree) m;
                Element e = trees.getElement(path);
                if (!(e instanceof ExecutableElement x)) {
                    return node("method", m).put("name", mt.getName().toString());
                }
                long s = start(m);
                Json.Obj o = Json.obj().put("k", x.getKind() == ElementKind.CONSTRUCTOR ? "ctor" : "method")
                        .put("name", x.getSimpleName().toString()).put("line", line(s)).put("p", span(m));
                o.flag("implicit", implicit(m));
                if (elements.getOrigin(x) != Elements.Origin.EXPLICIT) {
                    o.put("origin", elements.getOrigin(x).name().toLowerCase());
                }
                o.list("flags", flags(x)).flag("default", x.isDefault()).flag("varargs", x.isVarArgs())
                        .put("desc", tt.descriptor(x)).put("sig", tt.signature(x))
                        .list("typeParams", tt.typeParamList(x.getTypeParameters()));
                List<Object> params = Json.list();
                for (VariableTree p : mt.getParameters()) {
                    params.add(variable(path, p, false));
                }
                o.list("params", params);
                o.put("ret", x.getKind() == ElementKind.CONSTRUCTOR ? null : ty(x.getReturnType()));
                List<Object> thrown = Json.list();
                for (TypeMirror th : x.getThrownTypes()) {
                    thrown.add(ty(th));
                }
                o.list("throws", thrown);
                if (mt.getDefaultValue() != null) {
                    o.put("defaultValue", expr(path, (ExpressionTree) mt.getDefaultValue()));
                }
                if (mt.getBody() != null) {
                    returns.push(x.getKind() == ElementKind.CONSTRUCTOR ? types.getNoType(TypeKind.VOID)
                            : x.getReturnType());
                    try {
                        o.put("body", statement(path, mt.getBody()));
                    } finally {
                        returns.pop();
                    }
                }
                return o;
            }
            case VARIABLE -> {
                VariableTree v = (VariableTree) m;
                Element e = trees.getElement(path);
                long s = start(m);
                Json.Obj o = Json.obj().put("k", e != null && e.getKind() == ElementKind.ENUM_CONSTANT
                        ? "enum_constant" : "field").put("name", v.getName().toString()).put("line", line(s))
                        .put("p", span(m));
                o.flag("implicit", implicit(m));
                if (e != null) {
                    o.list("flags", flags(e)).put("t", ty(e.asType())).put("desc", tt.descriptor(e.asType()));
                    Object c = e instanceof VariableElement ve ? ve.getConstantValue() : null;
                    if (c != null) {
                        o.put("const", ConstFold.text(c));
                    }
                }
                if (v.getInitializer() != null) {
                    o.put("init", expr(path, v.getInitializer(), e != null ? e.asType() : null));
                }
                return o;
            }
            case BLOCK -> {
                BlockTree b = (BlockTree) m;
                long s = start(m);
                returns.push(types.getNoType(TypeKind.VOID));
                try {
                    return Json.obj().put("k", "initializer").flag("static", b.isStatic()).put("line", line(s))
                            .put("p", span(m)).put("body", node("block", m).put("stmts",
                                    statements(path, b.getStatements())));
                } finally {
                    returns.pop();
                }
            }
            case CLASS, INTERFACE, ENUM, RECORD, ANNOTATION_TYPE -> {
                Element e = trees.getElement(path);
                if (e instanceof TypeElement te) {
                    return classDecl(path, (ClassTree) m, te);
                }
                return null;
            }
            case EMPTY_STATEMENT -> {
                return null;
            }
            default -> {
                return node(m.getKind().name().toLowerCase(), m);
            }
        }
    }
}
