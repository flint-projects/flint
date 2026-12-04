// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/jtree"
)

// ---- statements ----

var stmtKinds = map[string]bool{"block": true, "local": true, "expr": true, "if": true, "while": true, "do": true,
	"for": true, "foreach": true, "labeled": true, "break": true, "continue": true, "return": true, "throw": true,
	"yield": true, "switch": true, "sync": true, "try": true, "assert": true, "local_class": true, "empty": true}

func (l *loader) stmts(ns []*jtree.Node) []*Node {
	var out []*Node
	for _, n := range ns {
		out = append(out, l.stmt(n))
	}
	return out
}

func (l *loader) stmt(n *jtree.Node) *Node {
	if n == nil {
		return nil
	}
	s := at(n, &Node{})
	switch n.K {
	case "block":
		s.K, s.Stmts = "Block", l.stmts(n.Stmts)
	case "local":
		s.K, s.Local, s.Name, s.Type, s.Mods = "Var", l.declLocal(n, n.Name), n.Name, l.sig(n, n.T), n.Flags
		s.Init = l.expr(n.Init)
	case "expr":
		if n.X != nil && n.X.K == "call" && n.X.CtorCall != "" {
			c := n.X
			s.K, s.Kind, s.Sym, s.Args = "CtorCall", c.CtorCall, l.methodRef(c.Callee), l.exprs(c.Args)
			if c.Recv != nil {
				s.Outer = l.expr(c.Recv) // outer.super(...)
			}
			return s
		}
		s.K, s.X = "ExprStmt", l.expr(n.X)
	case "if":
		s.K, s.Cond, s.Then, s.Else = "If", l.expr(n.C), l.stmt(n.Then), l.stmt(n.Else)
	case "while":
		s.K, s.Cond, s.Body = "While", l.expr(n.C), l.stmt(n.Body)
	case "do":
		s.K, s.Body, s.Cond = "DoWhile", l.stmt(n.Body), l.expr(n.C)
	case "for":
		s.K, s.Inits = "For", l.stmts(n.Inits)
		s.Cond, s.Update, s.Body = l.expr(n.C), l.stmts(n.Update), l.stmt(n.Body)
	case "foreach":
		s.K, s.X, s.Over = "ForEach", l.expr(n.X), n.Over
		s.Var = l.varDecl(n.Var)
		if n.Over == "iterable" {
			// B53 calls Java's own iterator(), hasNext() and next() (desugar), which the world classifies
			for _, sym := range []string{iterableIterator, iteratorHasNext, iteratorNext} {
				l.external(sym, "method", "abstract", "public")
			}
			l.external("T:java.lang.Iterable", "type")
			l.external("T:java.util.Iterator", "type")
		}
		for _, c := range n.Conv {
			// the element's conversions to the variable (B53 applies them to next()'s result)
			kind, to, _ := strings.Cut(c, ":")
			s.Conv = append(s.Conv, kind+":"+l.sig(n, to))
		}
		s.Body = l.stmt(n.Body)
	case "labeled":
		s.K, s.Label, s.Body = "Labeled", n.Label, l.stmt(n.Body)
	case "break":
		s.K, s.Label = "Break", n.Label
	case "continue":
		s.K, s.Label = "Continue", n.Label
	case "return":
		s.K, s.X = "Return", l.expr(n.X)
	case "throw":
		s.K, s.X = "Throw", l.expr(n.X)
	case "yield":
		s.K, s.X = "Yield", l.expr(n.X)
	case "switch":
		s.K, s.X = "Switch", l.expr(n.X)
		s.Kind, s.Cases = l.switchKind(n), l.cases(n.Cases)
	case "sync":
		s.K, s.Lock, s.Body = "Synchronized", l.expr(n.Lock), l.stmt(n.Body)
	case "try":
		s.K = "Try"
		if len(n.Resources) > 0 {
			// B54 closes each resource through AutoCloseable.close() and catches Exception (desugar)
			l.external(autoCloseableClose, "method", "abstract", "public")
			l.external("T:java.lang.AutoCloseable", "type")
			l.external("T:java.lang.Exception", "type")
		}
		for _, r := range n.Resources {
			if r.K == "local" {
				s.Resources = append(s.Resources, l.stmt(r))
			} else {
				s.Resources = append(s.Resources, l.expr(r))
			}
		}
		s.Body = l.stmt(n.Body)
		for _, c := range n.Catches {
			cn := at(c, &Node{K: "Catch"})
			cn.Var = l.varDecl(c.Param)
			if strings.HasPrefix(cn.Var.Type, "|") {
				cn.Types = strings.Split(cn.Var.Type[1:], "|")
			} else {
				cn.Types = []string{cn.Var.Type}
			}
			cn.Body = l.stmt(c.Body)
			s.Catches = append(s.Catches, cn)
		}
		s.Finally = l.stmt(n.Finally)
	case "assert":
		s.K, s.Cond, s.Detail = "Assert", l.expr(n.C), l.expr(n.Detail)
	case "local_class":
		s.K, s.Decl = "LocalClass", l.typeDecl(n.Decl, nil)
	case "empty":
		s.K = "Empty"
	default:
		s.K, s.Form = "Refused", "jtree statement "+n.K
	}
	return s
}

// varDecl is a variable a foreach, catch or pattern declares, as a Var without an initializer.
func (l *loader) varDecl(v *jtree.Node) *Node {
	return at(v, &Node{K: "Var", Local: l.declLocal(v, v.Name), Name: v.Name, Type: l.sig(v, v.T), Mods: v.Flags})
}

// switchKind is a switch's kind (int, char, string, enum, pattern) from its labels and its selector's type after
// conversion.
func (l *loader) switchKind(n *jtree.Node) string {
	for _, c := range n.Cases {
		for _, lab := range c.Labels {
			switch lab.K {
			case "binding", "record_pattern":
				return "pattern"
			}
			if lab.Sym != nil && lab.Sym.Kind == "enum_constant" {
				return "enum"
			}
		}
	}
	t := n.X.T
	for _, c := range n.X.Conv {
		k, to, _ := strings.Cut(c, ":")
		if k == "unbox" || k == "widen" {
			t = to
		}
	}
	if n.X.K == "parens" && n.X.X != nil && len(n.X.Conv) == 0 {
		for _, c := range n.X.X.Conv {
			if k, to, _ := strings.Cut(c, ":"); k == "unbox" || k == "widen" {
				t = to
			}
		}
	}
	switch t {
	case "char":
		return "char"
	case "byte", "short", "int":
		return "int"
	case "java.lang.String":
		return "string"
	}
	if l.kinds[t] == "enum" {
		return "enum"
	}
	return "pattern"
}

func (l *loader) cases(cs []*jtree.Node) []*Node {
	var out []*Node
	for _, c := range cs {
		cn := at(c, &Node{K: "Case", Arrow: c.Arrow})
		for _, lab := range c.Labels {
			switch lab.K {
			case "default":
				cn.Labels = append(cn.Labels, at(lab, &Node{K: "Default"}))
			case "binding":
				cn.Labels = append(cn.Labels, at(lab, &Node{K: "TypePattern", Var: l.varDecl(lab.Var)}))
			case "record_pattern":
				cn.Labels = append(cn.Labels, at(lab, &Node{K: "Refused", Form: "case pattern"}))
			default:
				cn.Labels = append(cn.Labels, l.expr(lab))
			}
		}
		cn.Guard = l.expr(c.Guard)
		cn.Stmts = l.stmts(c.Stmts)
		if c.Body != nil {
			if stmtKinds[c.Body.K] {
				cn.Body = l.stmt(c.Body)
			} else {
				cn.Body = l.expr(c.Body)
			}
		}
		out = append(out, cn)
	}
	return out
}

// ---- expressions ----

func (l *loader) exprs(ns []*jtree.Node) []*Node {
	var out []*Node
	for _, n := range ns {
		out = append(out, l.expr(n))
	}
	return out
}

// expr loads an expression with javac's conversions written out as Conv nodes around it, in javac's order.
func (l *loader) expr(n *jtree.Node) *Node {
	if n == nil {
		return nil
	}
	e := l.bare(n)
	if n.K == "compound" {
		return e // a compound assignment's conv is its own (CompoundAssign.conv), not a context's
	}
	for _, c := range n.Conv {
		kind, to, _ := strings.Cut(c, ":")
		t := "Ljava/lang/String;"
		if kind != "string" {
			t = l.sig(n, to)
		}
		e = &Node{K: "Conv", Kind: kind, T: t, X: e, P: e.P, Implicit: true}
	}
	return e
}

// isTypeName reports whether a qualifier names a type or package rather than a value.
func isTypeName(n *jtree.Node) bool {
	if n == nil {
		return false
	}
	if n.K == "type" {
		return true
	}
	if n.Sym == nil {
		return false
	}
	switch n.Sym.Kind {
	case "class", "interface", "enum", "record", "annotation_type", "package", "type_parameter":
		return true
	}
	return false
}

// this is an implicit or explicit this of the enclosing type named owner ("" for the innermost).
func (l *loader) this(n *jtree.Node, owner string, implicit bool) *Node {
	depth := 0
	t := ""
	for i := len(l.chain) - 1; i >= 0; i-- {
		if owner == "" || l.chain[i].name == owner {
			t = l.chain[i].this
			break
		}
		depth++
	}
	if t == "" {
		l.fail(n, "no enclosing instance of %s", owner)
	}
	th := at(n, &Node{K: "This", T: t, Depth: depth})
	th.Implicit = th.Implicit || implicit
	return th
}

// receiver is the implicit receiver of an unqualified instance member (via this or outer:<class>).
func (l *loader) receiver(n *jtree.Node) *Node {
	switch {
	case n.Via == "this":
		return l.this(n, "", true)
	case strings.HasPrefix(n.Via, "outer:"):
		return l.this(n, strings.TrimPrefix(n.Via, "outer:"), true)
	}
	return nil
}

func (l *loader) bare(n *jtree.Node) *Node {
	e := at(n, &Node{T: l.sig(n, n.T)})
	if n.Const != nil {
		e.C = l.constant(n, *n.Const, n.T)
	}
	switch n.K {
	case "literal":
		e.K = "Lit"
		if n.Lit == "null" {
			e.T = "N"
		}
	case "parens":
		// the parentheses carry no semantics; the count is kept for the printer (B4), on the node the context
		// converts (the inner expression with its own conversions)
		inner := l.expr(n.X)
		if inner != nil {
			inner.Parens++
		}
		return inner
	case "this":
		return l.this(n, "", false)
	case "super":
		th := l.this(n, "", false)
		th.T = e.T // super's type: the superclass
		return th
	case "ident":
		return l.name(n, e, nil)
	case "select":
		switch {
		case n.Name == "class":
			e.K, e.Type = "ClassLit", l.sig(n.X, n.X.T)
			return e
		case n.Name == "this" && n.X.Sym != nil:
			return l.this(n, n.X.Sym.Name, false)
		case n.Name == "super" && n.X.Sym != nil:
			// Outer.super (an enclosing instance as its superclass) or Iface.super (this as a direct
			// superinterface): javac's own sym is a made-up field named super
			owner := ""
			for _, c := range l.chain {
				if c.name == n.X.Sym.Name {
					owner = c.name
				}
			}
			th := l.this(n, owner, false)
			th.T = e.T
			return th
		}
		return l.name(n, e, n.X)
	case "call":
		l.call(n, e)
	case "new":
		e.K, e.Sym, e.Args, e.Varargs = "New", l.methodRef(n.Callee), l.exprs(n.Args), n.Varargs
		e.Outer = l.expr(n.Outer)
		if n.Body != nil {
			e.Decl = l.typeDecl(n.Body, nil)
		}
	case "new_array":
		e.K, e.Dims, e.Elems = "NewArray", l.exprs(n.Dims), l.exprs(n.Elems)
	case "lambda":
		e.K, e.Iface, e.Method = "Lambda", l.sig(n, n.Fn.Iface), l.methodRef(n.Fn.Method)
		_, e.Returns = l.mtype(n)
		e.CapturesThis = n.CapturesThis
		for _, c := range n.Captures {
			e.Captures = append(e.Captures, l.lookupLocal(n, c.Name, c.Decl))
		}
		for _, p := range n.Params {
			e.Params = append(e.Params, l.param(p, false))
		}
		if stmtKinds[n.Body.K] {
			e.Body = l.stmt(n.Body)
		} else {
			e.Body = l.expr(n.Body)
		}
	case "mref":
		e.K, e.Iface, e.Method = "MethodRef", l.sig(n, n.Fn.Iface), l.methodRef(n.Fn.Method)
		e.Types, e.Returns = l.mtype(n)
		e.Sym, e.Kind = l.methodRef(n.Target), n.Kind
		if n.Recv != nil && !isTypeName(n.Recv) {
			e.Recv = l.expr(n.Recv)
		}
	case "assign":
		e.K, e.Lhs, e.Rhs = "Assign", l.expr(n.Lhs), l.expr(n.Rhs)
	case "compound":
		e.K, e.Op, e.OpType, e.Lhs, e.Rhs = "CompoundAssign", n.Op, l.sig(n, n.OpType), l.expr(n.Lhs), l.expr(n.Rhs)
		for _, c := range n.Conv {
			kind, to, _ := strings.Cut(c, ":")
			e.Conv = append(e.Conv, kind+":"+l.sig(n, to))
		}
		return e // the compound's conv is its own (variable to opType and back), not a context conversion
	case "binary":
		if n.OpClass == "string" {
			return l.concat(n, e)
		}
		e.K, e.Op, e.OpType, e.L, e.R = "Binary", n.Op, l.sig(n, n.OpType), l.expr(n.L), l.expr(n.R)
	case "unary":
		e.K, e.Op, e.X = "Unary", n.Op, l.expr(n.X)
		switch n.Op {
		case "++", "--", "post++", "post--":
			e.K = "IncDec"
		}
	case "cond":
		e.K, e.Cond, e.Then, e.Else = "Cond", l.expr(n.C), l.expr(n.A), l.expr(n.B)
	case "instanceof":
		e.K, e.X = "InstanceOf", l.expr(n.X)
		switch {
		case n.Pattern == nil:
			e.Type = l.sig(n, n.Type)
		case n.Pattern.K == "binding":
			e.Var = l.varDecl(n.Pattern.Var)
			e.Type = e.Var.Type
		default:
			return at(n, &Node{K: "Refused", Form: "record pattern"})
		}
	case "cast":
		e.K, e.Kind, e.Type, e.X = "Cast", n.Cast, l.sig(n, n.Type), l.expr(n.X)
	case "index":
		e.K, e.X, e.I = "ArrayGet", l.expr(n.A), l.expr(n.I)
	case "switch_expr":
		e.K, e.X, e.Kind, e.Cases = "SwitchExpr", l.expr(n.X), l.switchKind(n), l.cases(n.Cases)
	default:
		return at(n, &Node{K: "Refused", Form: "jtree expression " + n.K})
	}
	return e
}

// name loads an identifier or a field select: a local, a field, a static field, or an array's length.
func (l *loader) name(n *jtree.Node, e *Node, qualifier *jtree.Node) *Node {
	s := n.Sym
	switch {
	case s == nil:
		return at(n, &Node{K: "Refused", Form: "unresolved name", Why: n.Name})
	case s.Local():
		e.K, e.Local = "Local", l.lookupLocal(n, n.Name, s.Decl)
	case s.Field() && s.Owner == "Array" && s.Name == "length":
		e.K, e.X = "ArrayLen", l.expr(qualifier)
	case s.Field() && s.Static:
		if qualifier != nil && !isTypeName(qualifier) {
			return at(n, &Node{K: "Refused", Form: "static member through an expression", Why: n.Name})
		}
		e.K, e.Sym = "GetStatic", l.fieldRef(n, s)
	case s.Field():
		e.K, e.Sym = "GetField", l.fieldRef(n, s)
		if qualifier != nil {
			e.Recv = l.expr(qualifier)
		} else {
			e.Recv = l.receiver(n)
		}
		if e.Recv == nil {
			l.fail(n, "instance field %s without a receiver", n.Name)
		}
	default:
		return at(n, &Node{K: "Refused", Form: "a " + s.Kind + " name as a value", Why: n.Name})
	}
	return e
}

func (l *loader) call(n *jtree.Node, e *Node) {
	e.K, e.Sym, e.Dispatch, e.Varargs = "Call", l.methodRef(n.Callee), n.Dispatch, n.Varargs
	switch {
	case n.Recv != nil && isTypeName(n.Recv):
	case n.Recv != nil:
		e.Recv = l.expr(n.Recv)
	default:
		e.Recv = l.receiver(n)
	}
	e.Args = l.exprs(n.Args)
	if polymorphic(n.Callee) {
		// JLS 15.12.3: a signature-polymorphic method (VarHandle's access modes, MethodHandle.invoke) is invoked
		// with its arguments' own types: javac packs no array and boxes nothing (its invokevirtual descriptor is
		// the invocation type), whatever the declared Object... says
		e.Varargs = false
		for i, a := range e.Args {
			for a.K == "Conv" && a.Kind == "box" && a.Implicit {
				a = a.X
			}
			e.Args[i] = a
		}
	}
	for _, t := range n.TypeArgs {
		e.TypeArgs = append(e.TypeArgs, l.sig(n, t))
	}
	for name, t := range n.Inferred {
		e.Inferred = append(e.Inferred, name+"="+l.sig(n, t))
	}
	sort.Strings(e.Inferred)
}

// polymorphic reports whether javac resolved a call to a signature-polymorphic method (JLS 15.12.3): a varargs
// method of VarHandle whose one parameter is Object[] (its access modes), or MethodHandle's invoke and invokeExact.
func polymorphic(m *jtree.MethodRef) bool {
	if m == nil || !m.Varargs || len(m.Params) != 1 || m.Params[0] != "java.lang.Object[]" {
		return false
	}
	return m.Owner == "java.lang.invoke.VarHandle" ||
		m.Owner == "java.lang.invoke.MethodHandle" && (m.Name == "invoke" || m.Name == "invokeExact")
}

// concat flattens a left-nested chain of string + into one Concat (compiler-ir.md 1.3, item 8); a parenthesized
// operand stays one operand. A chain javac folded to a constant keeps its operands too, with the folded value as
// the Concat's c (B4): the operators pass folds a chain of literals into one literal, and keeps a constant that
// names a field (`PREFIX + "x"`) as the concatenation the source wrote.
func (l *loader) concat(n *jtree.Node, e *Node) *Node {
	var operands []*jtree.Node
	cur := n
	for cur.K == "binary" && cur.OpClass == "string" && len(cur.Conv) == 0 {
		operands = append([]*jtree.Node{cur.R}, operands...)
		cur = cur.L
	}
	operands = append([]*jtree.Node{cur}, operands...)
	e.K, e.Args = "Concat", l.exprs(operands)
	return e
}

// mtype is a functional expression's method type as a member of its target (javac's `mtype`, given for a
// wildcard-free target): the parameter and result signatures B50's class implements; none when javac gives none.
func (l *loader) mtype(n *jtree.Node) ([]string, string) {
	if n.Fn == nil || !strings.HasPrefix(n.Fn.MType, "(") {
		return nil, ""
	}
	t := n.Fn.MType
	depth, end := 0, -1
	for i := 1; i < len(t) && end < 0; i++ {
		switch t[i] {
		case '<':
			depth++
		case '>':
			depth--
		case ')':
			if depth == 0 {
				end = i
			}
		}
	}
	if end < 0 {
		return nil, ""
	}
	var params []string
	depth, start := 0, 1
	for i := 1; i <= end; i++ {
		switch c := t[i]; {
		case c == '<':
			depth++
		case c == '>':
			depth--
		case (c == ',' && depth == 0) || i == end:
			if p := strings.TrimSpace(t[start:i]); p != "" {
				params = append(params, l.sig(n, p))
			}
			start = i + 1
		}
	}
	return params, l.sig(n, strings.TrimSpace(t[end+1:]))
}
