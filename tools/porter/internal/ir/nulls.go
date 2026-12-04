// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

// NullsName is the nulls pass's name.
const NullsName = "nulls"

// NullsPass is L11 (compiler-ir.md 2.1, 1.10): Java's NullPointerException check points (R8). A call through a class
// reference (B22), on a call's result (B29) and a field of another object of the class (B26) is checked where Java
// checks it, unless D can't hold null there (a struct or enum value type) or a pattern binding already tested it
// (`if (!(o instanceof T t)) return ...;` leaves t non-null). The check points are marked on the node (facts
// "nulls": the rule); order places each check in front of its statement, in Java's evaluation order. instanceof is
// B25: D's dynamic cast, `cast(T) x !is null`; a pattern's binding is order's to declare.
var NullsPass = &Pass{Name: NullsName, Version: 1, Stage: StageJL, Needs: []string{"fir", "calls"},
	Gives: []string{"nulls"}, After: []string{CallsName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { nullsCode(cd, decls) })
		return nil
	}}

// Check-point marks (facts["nulls"]).
const (
	checkB22        = "B22"       // the receiver of a call through a reference
	checkB26        = "B26"       // the object of another object's field
	checkB29        = "B29"       // a call's result a call is made on: a temporary, then its check
	checkB29Value   = "B29 value" // the same on a D value type: a temporary, no check
	checkB27        = "B27"       // a synchronized statement's lock (on the statement)
	nullsFact       = NullsName
	nullHelper      = "throwNullPointerException"
	nullHelperQuals = "flint.java.internal.nullcheck"
)

func nullsCode(cd code, decls Decls) {
	n := &nulls{cd: cd, decls: decls, nonNull: map[string]bool{}}
	for _, root := range codeRoots(cd.member) {
		*root = n.stmt(*root)
	}
}

type nulls struct {
	cd      code
	decls   Decls
	nonNull map[string]bool // pattern bindings a guard leaves non-null, by local symbol
}

// stmt marks a statement's expressions, then its nested statements, in source order (a guard's binding is non-null
// after the guard).
func (u *nulls) stmt(n *Node) *Node {
	if n == nil || n.K == "Refused" {
		return n
	}
	spec := Spec(n.K)
	if spec != nil && spec.Category == Expr {
		return u.expr(n)
	}
	for _, ch := range n.Children() {
		c := ch.Node
		if s := Spec(c.K); s != nil && s.Category == Expr {
			n.setChild(ch, u.expr(c))
		}
	}
	guarded := ""
	if n.K == "If" && n.By == DesugarName {
		// B54: desugar's `if (r !is null) { ... r.close() ... }` proves r in its then branch
		if c := n.Cond; c.K == "Is" && c.Neg && c.L.K == "Local" && c.R.K == "Lit" && c.R.T == sigNull &&
			!u.nonNull[c.L.Local] {
			guarded = c.L.Local
		}
	}
	for _, ch := range n.Children() {
		c := ch.Node
		if s := Spec(c.K); s == nil || s.Category != Expr {
			if c.K == "Type" || c.K == "LocalClass" {
				continue
			}
			if guarded != "" {
				u.nonNull[guarded] = ch.Field == "then"
			}
			n.setChild(ch, u.stmt(c))
		}
	}
	if guarded != "" {
		delete(u.nonNull, guarded)
	}
	if n.K == "Synchronized" {
		// B27: Java throws NullPointerException for a null lock before it enters the monitor
		l := n.Lock
		if l.K != "This" && l.K != "Refused" && classType(l.T) && !u.decls.ValueType(l.T) &&
			!(l.K == "Local" && u.nonNull[l.Local]) {
			mark(n, checkB27)
		}
	}
	if n.K == "NullCheck" && n.X.K == "Local" {
		u.nonNull[n.X.Local] = true // B53: the iterator, checked once before the loop
	}
	if n.K == "If" && n.Else == nil && jumps(n.Then) {
		cond := n.Cond
		if cond.K == "Unary" && cond.Op == "!" && cond.X.K == "InstanceOf" && cond.X.Var != nil {
			u.nonNull[cond.X.Var.Local] = true
		}
	}
	return n
}

// jumps reports whether a statement always leaves its block (Java's definite jump: return, throw, break, continue).
func jumps(s *Node) bool {
	switch s.K {
	case "Break", "Return", "Throw", "Continue":
		return true
	case "Block":
		return len(s.Stmts) > 0 && jumps(s.Stmts[len(s.Stmts)-1])
	case "If":
		return s.Else != nil && jumps(s.Then) && jumps(s.Else)
	}
	return false
}

func (u *nulls) expr(n *Node) *Node {
	tested := testedBindings(n)
	return rewrite(n, func(x *Node) *Node {
		if refusedChild(x) {
			return x
		}
		switch x.K {
		case "DCall", "Access":
			switch {
			case contains(x.Rules, "B22") && x.Recv != nil:
				if !u.decls.ValueType(x.Recv.T) && !tested[x] && !(x.Recv.K == "Local" && u.nonNull[x.Recv.Local]) {
					mark(x, checkB22)
				}
			case contains(x.Rules, "B29") && x.Recv != nil:
				if u.decls.ValueType(x.Recv.T) {
					mark(x, checkB29Value)
				} else {
					mark(x, checkB29)
				}
			}
		case "GetField":
			if contains(x.Rules, "B26") && !(x.Recv.K == "Local" && u.nonNull[x.Recv.Local]) && !tested[x] {
				mark(x, checkB26)
			}
		case "InstanceOf":
			if x.Var != nil || x.DType == "" {
				return x // a pattern's binding is declared by order
			}
			// B25: D's dynamic cast; null for a null or other object, as Java's test is false
			cast := &Node{K: "DynCast", Type: x.Type, DType: x.DType, X: x.X, T: x.Type, Implicit: true, By: NullsName}
			null := &Node{K: "Lit", T: sigNull, Implicit: true}
			is := &Node{K: "Is", L: cast, R: null, Neg: true, T: "Z", P: x.P, Implicit: x.Implicit, By: NullsName}
			is.Rules = append(is.Rules, x.Rules...)
			return keepParens(x, is)
		}
		return x
	})
}

// testedBindings are the check points a pattern binding's own test proves non-null (B25): in `x instanceof T t && e`,
// t is non-null wherever e reads it, unless e assigns it. These are only ever in a conditionally evaluated operand,
// which the body translator refuses whole.
func testedBindings(n *Node) map[*Node]bool {
	var safe map[*Node]bool
	Walk(n, "", func(_ string, x *Node) bool {
		if x.K == "Lambda" || x.K == "Type" || x.K == "Refused" {
			return false
		}
		if x.K != "Binary" || x.Op != "&&" {
			return true
		}
		vars := map[string]bool{}
		conjunctBindings(x.L, vars)
		Walk(x.R, "", func(_ string, y *Node) bool {
			switch y.K {
			case "Assign", "CompoundAssign":
				if y.Lhs.K == "Local" {
					delete(vars, y.Lhs.Local)
				}
			case "IncDec":
				if y.X.K == "Local" {
					delete(vars, y.X.Local)
				}
			}
			return true
		})
		if len(vars) == 0 {
			return true
		}
		Walk(x.R, "", func(_ string, y *Node) bool {
			if (y.K == "DCall" || y.K == "Access" || y.K == "GetField") && y.Recv != nil && y.Recv.K == "Local" &&
				vars[y.Recv.Local] {
				if safe == nil {
					safe = map[*Node]bool{}
				}
				safe[y] = true
			}
			return y.K != "Lambda" && y.K != "Type"
		})
		return true
	})
	return safe
}

// conjunctBindings are the pattern bindings declared by the instanceof tests an && operand is a conjunction of.
func conjunctBindings(n *Node, vars map[string]bool) {
	switch {
	case n.K == "InstanceOf" && n.Var != nil:
		vars[n.Var.Local] = true
	case n.K == "Binary" && n.Op == "&&":
		conjunctBindings(n.L, vars)
		conjunctBindings(n.R, vars)
	}
}

// mark records a check point on a node.
func mark(n *Node, rule string) {
	if n.Facts == nil {
		n.Facts = map[string]string{}
	}
	n.Facts[nullsFact] = rule
}

// evalOrder are an expression's operand slots in Java's evaluation order (JLS 15.7): a receiver before the
// arguments, left before right, a condition before its branches.
func evalOrder(n *Node) []**Node {
	var out []**Node
	add := func(p **Node) {
		if *p != nil {
			out = append(out, p)
		}
	}
	list := func(l []*Node) {
		for i := range l {
			add(&l[i])
		}
	}
	switch n.K {
	case "Call", "DCall", "Access":
		add(&n.Recv)
		list(n.Args)
	case "New":
		add(&n.Outer)
		list(n.Args)
	case "Binary", "Is":
		add(&n.L)
		add(&n.R)
	case "Assign", "CompoundAssign":
		add(&n.Lhs)
		add(&n.Rhs)
	case "Cond":
		add(&n.Cond)
		add(&n.Then)
		add(&n.Else)
	case "ArrayGet", "CheckedIndex":
		add(&n.X)
		add(&n.I)
	case "GetField":
		add(&n.Recv)
	case "Concat", "Cat":
		list(n.Args)
	case "NewArray":
		list(n.Dims)
		list(n.Elems)
	case "Unary", "IncDec", "Cast", "Conv", "DynCast", "SliceIsNull", "AnyIsNull", "AnyOf", "Dup", "DMember",
		"ArrayLen", "InstanceOf":
		add(&n.X)
	}
	return out
}
