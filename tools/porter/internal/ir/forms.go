// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
)

// The Java forms of slices J2 and J3 (ADR-037 Phase B; coordination notes/engine-reports/j2objc-passes.md §2.4, §2.7,
// §2.8). The algorithms are J2ObjC's (google/j2objc, Apache-2.0: Rewriter's try-with-resources, SwitchRewriter and
// SwitchConstructRewriter, LabelRewriter), re-implemented here from that description over the FIR; desugar rewrites
// each form into statements the later passes already lower, so every expression inside still goes through convert,
// operators, calls, nulls and order.

// at marks a node desugar made up.
func (d *desugar) at(n *Node) *Node {
	n.Implicit, n.By = true, DesugarName
	return n
}

// variable declares a fresh Java local of desugar's (its D name the scopes', suffixed when it would shadow).
func (d *desugar) variable(name, t string, init *Node) *Node {
	return d.at(&Node{K: "Var", Local: d.local(), Name: name, Type: t, Init: init})
}

func (d *desugar) ref(v *Node) *Node {
	return d.at(&Node{K: "Local", Local: v.Local, T: v.Type})
}

func nullLit() *Node { return &Node{K: "Lit", T: sigNull, Implicit: true, By: DesugarName} }

func (d *desugar) block(stmts ...*Node) *Node { return d.at(&Node{K: "Block", Stmts: stmts}) }

// ---- B54: try-with-resources (JLS 14.20.3) ----

const (
	autoCloseableClose = "M:java.lang.AutoCloseable.close()V"
	sigException       = "Ljava/lang/Exception;"
)

// resources is B54. The extended form (with catch or finally) is the basic form inside a try that keeps them; the
// basic form takes one resource at a time, the rest nested in its body:
//
//	{
//	    R r = init;
//	    scope (success)
//	        if (r !is null) r.close();
//	    try { body }
//	    catch (Exception t)
//	    {
//	        if (r !is null)
//	        {
//	            try { r.close(); }
//	            catch (Exception suppressed) { addSuppressed(t, suppressed); }
//	        }
//	        throw t;
//	    }
//	}
//
// This is JLS 14.20.3's expansion (J2ObjC's `primary` variable and finally) in the form D admits: D forbids a catch
// inside a finally block, so the close after the body completes (normally, or by return, break or continue) is
// `scope (success)`, which runs on every exit but an exception's and lets close()'s exception propagate, and the
// close after the body throws is in the catch, where the primary exception is in hand. The resource is closed only
// when its initializer completed, innermost first. close() is AutoCloseable's, dispatched on the resource's type as
// javac's is. Java's Throwable is D's (R8); every Java throwable Flint compiles is a D Exception (Java's Errors
// that code catches are Exception subclasses), so the catch is D's Exception: a D Error (an assertion, a range
// error) is a bug that aborts, not a Java exception, and skips the close, as B28 keeps it. A resource that is an
// expression (Java 9: an effectively final variable or a field) is the variable itself, or is evaluated once into
// one. `addSuppressed` is flint:java's R8 function.
func (d *desugar) resources(n *Node) *Node {
	if len(n.Resources) == 0 {
		return n
	}
	for _, r := range n.Resources {
		if r.K == "Refused" {
			return r
		}
	}
	inner := d.basic(n.Resources, n.Body)
	if len(n.Catches) == 0 && n.Finally == nil {
		tag(inner, "B54")
		return inner
	}
	n.Resources, n.Body = nil, d.block(inner)
	tag(n, "B54")
	return n
}

// basic is the basic form over the resources left.
func (d *desugar) basic(resources []*Node, body *Node) *Node {
	if len(resources) == 0 {
		return body
	}
	var stmts []*Node
	var res *Node // the variable that holds the resource
	switch r := resources[0]; {
	case r.K == "Var":
		res = r
		stmts = append(stmts, r)
	case r.K == "Local":
		res = &Node{K: "Var", Local: r.Local, Type: r.T}
	default:
		res = d.variable("resource", r.T, r)
		stmts = append(stmts, res)
	}
	rest := d.basic(resources[1:], body)
	if rest.K != "Block" {
		rest = d.block(rest)
	}
	closeCall := func() *Node {
		return d.at(&Node{K: "ExprStmt", X: d.at(&Node{K: "Call", Sym: autoCloseableClose, Dispatch: "interface",
			Recv: d.ref(res), T: "V"})})
	}
	notNull := func(v *Node) *Node {
		return d.at(&Node{K: "Binary", Op: "!=", OpType: sigObject, L: d.ref(v), R: nullLit(), T: "Z"})
	}
	caught := d.at(&Node{K: "Var", Local: d.local(), Name: "t", Type: sigException})
	suppressed := d.at(&Node{K: "Var", Local: d.local(), Name: "suppressed", Type: sigException})
	addImportEntry(d.cd.owner, "addSuppressed=flint.java.lang.throwable.addSuppressed")
	suppress := d.at(&Node{K: "ExprStmt", X: d.at(&Node{K: "DCall", Callee: "addSuppressed",
		Args: []*Node{d.ref(caught), d.ref(suppressed)}, T: "V"})})
	tag(suppress.X, "B54")
	closeQuietly := d.at(&Node{K: "Try", Body: d.block(closeCall()), Catches: []*Node{d.at(&Node{K: "Catch",
		Var: suppressed, Types: []string{sigException}, Body: d.block(suppress)})}})
	onThrow := d.block(d.at(&Node{K: "If", Cond: notNull(res), Then: d.block(closeQuietly)}),
		d.at(&Node{K: "Throw", X: d.ref(caught)}))
	onExit := d.at(&Node{K: "ScopeExit", Kind: "success", Body: d.at(&Node{K: "If", Cond: notNull(res),
		Then: closeCall()})})
	tag(onExit, "B54")
	try := d.at(&Node{K: "Try", Body: rest, Catches: []*Node{d.at(&Node{K: "Catch", Var: caught,
		Types: []string{sigException}, Body: onThrow})}})
	tag(try, "B54")
	stmts = append(stmts, onExit, try)
	return d.block(stmts...)
}

// ---- B51 and B52: switch expressions and pattern switches (J2ObjC's SwitchRewriter, SwitchConstructRewriter) ----

// switchValue is B51 for the statement s: each switch expression s evaluates first (nothing with an effect is
// evaluated before it in s, and it is not in a conditionally evaluated operand or a loop's condition) becomes a
// statement switch before s that assigns a fresh variable at each yield, and s reads the variable. Java forbids
// jumping out of a switch expression, so the temporary form is exact (J2ObjC's block expression would be a D closure
// frame). A yield inside a nested loop or switch breaks out through the statement switch's own label.
func (d *desugar) switchValues(s *Node) []*Node {
	var slots []**Node
	switch s.K {
	case "Return", "Throw", "ExprStmt":
		slots = []**Node{&s.X}
	case "Var":
		slots = []**Node{&s.Init}
	case "If", "Switch":
		if s.K == "If" {
			slots = []**Node{&s.Cond}
		} else {
			slots = []**Node{&s.X}
		}
	default:
		return nil
	}
	var pre []*Node
	for _, slot := range slots {
		if *slot == nil {
			continue
		}
		*slot = d.firstSwitch(*slot, &pre, false)
	}
	return pre
}

// firstSwitch replaces the switch expressions evaluated first in n, in Java's order, by their variables; after an
// operand with an effect, or in a conditional operand, a switch expression is left for control to refuse.
func (d *desugar) firstSwitch(n *Node, pre *[]*Node, late bool) *Node {
	if n == nil || n.K == "Refused" || n.K == "Lambda" || n.K == "MethodRef" || n.K == "LocalClass" ||
		(n.K == "New" && n.Decl != nil) {
		return n
	}
	if n.K == "SwitchExpr" {
		if late {
			return n
		}
		v, sw := d.switchExpr(n)
		if sw == nil {
			return n
		}
		*pre = append(*pre, v, sw)
		return keepParens(n, d.ref(v))
	}
	conditional := (n.K == "Binary" && (n.Op == "&&" || n.Op == "||")) || n.K == "Cond"
	for i, slot := range evalOrder(n) {
		*slot = d.firstSwitch(*slot, pre, late || (conditional && i > 0))
		late = late || !pure(*slot)
	}
	return n
}

// pure reports whether evaluating an operand can have no effect desugar would have to keep in order: a literal, a
// local, this, or a field or array read of those, and operators over them.
func pure(n *Node) bool {
	switch n.K {
	case "Lit", "Local", "This", "ClassLit":
		return true
	case "GetField":
		return n.Recv == nil || pure(n.Recv)
	case "GetStatic":
		return true
	case "Conv", "Unary", "Cast", "Binary", "Cond", "InstanceOf", "Concat":
		if n.K == "Unary" && (n.Op == "++" || n.Op == "--") {
			return false
		}
		for _, slot := range evalOrder(n) {
			if !pure(*slot) {
				return false
			}
		}
		return n.Var == nil
	}
	return false
}

// switchExpr is the variable and the statement switch for one switch expression, or nil when its form isn't one
// B51 takes.
func (d *desugar) switchExpr(n *Node) (*Node, *Node) {
	v := d.variable("selected", n.T, nil)
	tag(v, "B51")
	label := "switch" + strconv.Itoa(d.labels+1)
	pattern := n.Kind == "pattern"
	nested := false
	assign := func(x *Node) *Node {
		out := d.at(&Node{K: "ExprStmt", X: d.at(&Node{K: "Assign", Lhs: d.ref(v), Rhs: x, T: n.T})})
		tag(out, "B51")
		return out
	}
	// yield is a yield's statements: the assignment, then the jump out of the switch (the statement switch's break;
	// its label's from inside a nested loop or switch, and always from B52's if-chain unless the yield ends its case)
	yield := func(y *Node, depth int, last bool) []*Node {
		out := []*Node{assign(y.X)}
		switch {
		case pattern && depth == 0 && last:
		case pattern || depth > 0:
			nested = true
			out = append(out, d.at(&Node{K: "Break", Label: label}))
		default:
			out = append(out, d.at(&Node{K: "Break"}))
		}
		return out
	}
	var stmt func(s *Node, depth int, last bool) *Node
	list := func(stmts []*Node, depth int, last bool) []*Node {
		var out []*Node
		for i, st := range stmts {
			end := last && i == len(stmts)-1
			if st != nil && st.K == "Yield" {
				out = append(out, yield(st, depth, end)...)
				continue
			}
			out = append(out, stmt(st, depth, end))
		}
		return out
	}
	stmt = func(s *Node, depth int, last bool) *Node {
		if s == nil {
			return nil
		}
		switch s.K {
		case "Yield":
			return d.block(yield(s, depth, last)...)
		case "LocalClass", "Refused":
			return s
		case "Block":
			s.Stmts = list(s.Stmts, depth, last)
			return s
		case "If":
			s.Then = stmt(s.Then, depth, last)
			s.Else = stmt(s.Else, depth, last)
			return s
		case "While", "DoWhile", "For", "ForEach", "Switch":
			depth++
		}
		for _, ch := range s.Children() {
			switch c := ch.Node; {
			case c.K == "Case":
				c.Stmts = list(c.Stmts, depth, false)
				if c.Body != nil && c.Body.K != "Yield" {
					c.Body = stmt(c.Body, depth, false)
				}
			case c.K == "Catch":
				c.Body = stmt(c.Body, depth, false)
			default:
				if sp := Spec(c.K); sp != nil && sp.Category == Stmt {
					s.setChild(ch, stmt(c, depth, false))
				}
			}
		}
		return s
	}
	sw := d.at(&Node{K: "Switch", X: n.X, Kind: n.Kind, Cases: n.Cases, P: n.P})
	for _, c := range sw.Cases {
		if c.Arrow && c.Body != nil {
			if sp := Spec(c.Body.K); sp != nil && sp.Category == Expr {
				// `case X -> e;` yields e
				c.Body = d.at(&Node{K: "Yield", X: c.Body})
			}
		}
		if c.Body != nil {
			if c.Body.K == "Yield" {
				c.Body = d.block(yield(c.Body, 0, true)...)
			} else {
				c.Body = stmt(c.Body, 0, true)
			}
		}
		c.Stmts = list(c.Stmts, 0, false)
	}
	tag(sw, "B51")
	if pattern {
		out := d.patterns(sw)
		if out == nil {
			return nil, nil
		}
		if nested {
			d.labels++
			out = d.at(&Node{K: "Labeled", Label: label, Body: d.block(out)})
		}
		return v, out
	}
	d.arrows(sw)
	if nested {
		d.labels++
		l := d.at(&Node{K: "Labeled", Label: label, Body: sw})
		return v, l
	}
	return v, sw
}

// patterns is B52: a switch whose cases are type patterns (with guards, `case null` and default) is an if-chain over
// instanceof tests, B25's bindings, on the selector evaluated once. Java throws NullPointerException for a null
// selector unless a `case null` takes it; arrow cases only (a pattern can't be fallen into). Other labels in a pattern
// switch (constants, record patterns) stay refused.
func (d *desugar) patterns(n *Node) *Node {
	var stmts []*Node
	sel := n.X
	if sel == nil || sel.K == "Refused" {
		return nil
	}
	var selVar *Node
	if sel.K == "Local" {
		selVar = &Node{K: "Var", Local: sel.Local, Type: sel.T}
	} else {
		selVar = d.variable("selector", sel.T, sel)
		stmts = append(stmts, selVar)
	}
	hasNull := false
	for _, c := range n.Cases {
		if !c.Arrow || c.Body == nil {
			return nil
		}
		for _, l := range c.Labels {
			switch {
			case l.K == "Lit" && l.T == sigNull:
				hasNull = true
			case l.K == "TypePattern", l.K == "Default":
			default:
				return nil
			}
		}
	}
	if !hasNull {
		stmts = append(stmts, d.at(&Node{K: "NullCheck", X: d.ref(selVar), Callee: nullHelper}))
	}
	var chain, last *Node
	var fallback *Node
	for _, c := range n.Cases {
		body := c.Body
		if sp := Spec(body.K); sp != nil && sp.Category == Expr {
			body = d.at(&Node{K: "ExprStmt", X: body})
		}
		if body.K != "Block" {
			body = d.block(body)
		}
		var cond *Node
		isDefault := false
		for _, l := range c.Labels {
			var test *Node
			switch l.K {
			case "Default":
				isDefault = true
				continue
			case "Lit":
				test = d.at(&Node{K: "Binary", Op: "==", OpType: sigObject, L: d.ref(selVar), R: nullLit(), T: "Z"})
			case "TypePattern":
				test = d.at(&Node{K: "InstanceOf", X: d.ref(selVar), Type: l.Var.Type, Var: l.Var, T: "Z"})
			}
			if cond == nil {
				cond = test
			} else {
				cond = d.at(&Node{K: "Binary", Op: "||", OpType: "Z", L: cond, R: test, T: "Z"})
			}
		}
		if isDefault {
			fallback = body
			continue
		}
		if c.Guard != nil {
			cond = d.at(&Node{K: "Binary", Op: "&&", OpType: "Z", L: cond, R: c.Guard, T: "Z"})
		}
		branch := d.at(&Node{K: "If", Cond: cond, Then: body})
		if chain == nil {
			chain = branch
		} else {
			last.Else = branch
		}
		last = branch
	}
	if fallback != nil {
		if last == nil {
			chain = fallback
		} else {
			last.Else = fallback
		}
	}
	if chain != nil {
		stmts = append(stmts, chain)
	}
	out := d.block(stmts...)
	tag(out, "B52")
	return out
}

// ---- B55: a label on a block (J2ObjC's LabelRewriter, the case D has no labelled break for) ----

// labeledBlock is B55: `L: { ... break L; ... }` is the block, then a D label after it, and each `break L` a goto
// to that label. The goto leaves the block's scope, so it skips no declaration (D's rule, as C's); each label's D
// name is unique in the member (`L_end`, `L_end2`, ...), as Java may reuse a label name.
func (c *control) labeledBlock(n *Node) *Node {
	if c.used == nil {
		c.used = map[string]bool{}
	}
	end := n.Label + "_end"
	for i := 2; c.used[end]; i++ {
		end = n.Label + "_end" + strconv.Itoa(i)
	}
	c.used[end] = true
	c.used[n.Label] = true
	var visit func(s *Node) *Node
	visit = func(s *Node) *Node {
		if s == nil {
			return nil
		}
		switch s.K {
		case "Break":
			if s.Label == n.Label {
				g := &Node{K: "Goto", Label: end, P: s.P, Implicit: s.Implicit, By: ControlName}
				tag(g, "B55")
				return g
			}
			return s
		case "LocalClass", "Refused":
			return s
		}
		for _, ch := range s.Children() {
			if sp := Spec(ch.Node.K); sp != nil && (sp.Category == Stmt || ch.Node.K == "Case" || ch.Node.K == "Catch") {
				s.setChild(ch, visit(ch.Node))
			}
		}
		return s
	}
	body := visit(n.Body)
	body = c.stmt(body)
	if body.K == "Refused" {
		return body
	}
	mark := &Node{K: "Labeled", Label: end, Body: &Node{K: "Block", Implicit: true, By: ControlName}, Implicit: true,
		By: ControlName}
	tag(mark, "B55")
	out := &Node{K: "Block", Stmts: []*Node{body, mark}, P: n.P, Implicit: true, By: ControlName}
	tag(out, "B55")
	return out
}

// ---- B56: compound assignment and ++/-- on a boxed variable (J2ObjC's Autoboxer, J4) ----

// boxedUpdate is B56 for a statement `x op= v;`, `x++;` or `--x;` whose variable is a boxed primitive (R5's
// Nullable): `x = box((T) (unbox(x) op v))`, with javac's own conversions (the compound's conv: the variable's
// unboxing and widening into the operation type, then the narrowing and boxing back). convert lowers the boxing and
// the unboxing, which throws NullPointerException for a null x as Java does (R8), and reads x twice: B35 admits only
// a variable (a local, a field of this object, a static), so the variable is evaluated once, as J2ObjC's
// address-taking helper does. As a value (`y = x++`) the form stays B5's.
func (d *desugar) boxedUpdate(s *Node) {
	if s.K != "ExprStmt" || s.X == nil {
		return
	}
	n := s.X
	for n.K == "Conv" && n.X != nil {
		n = n.X // the value of an expression statement is discarded, and so are its conversions
	}
	var lhs, rhs *Node
	op, opType := "", ""
	var conv []string
	switch n.K {
	case "CompoundAssign":
		lhs, rhs, op, opType, conv = n.Lhs, n.Rhs, n.Op, n.OpType, n.Conv
	case "IncDec":
		lhs = n.X
		prim := boxes[lhs.T]
		if prim == "" {
			return
		}
		op = "+"
		if n.Op == "--" || n.Op == "post--" {
			op = "-"
		}
		opType = unaryPromote(prim)
		one := "1"
		rhs = d.at(&Node{K: "Lit", T: opType, C: one})
		conv = []string{"unbox:" + prim}
		if opType != prim {
			conv = append(conv, "widen:"+opType, "narrow:"+prim)
		}
		conv = append(conv, "box:"+lhs.T)
	default:
		return
	}
	if boxes[lhs.T] == "" || !variable(lhs) || op == "" || (opType == sigString) {
		return
	}
	read := implicitCopy(lhs)
	read.Rules = nil
	var operand *Node = read
	i := 0
	for ; i < len(conv); i++ {
		if operand.T == opType {
			break
		}
		kind, to, _ := strings.Cut(conv[i], ":")
		operand = d.at(&Node{K: "Conv", Kind: kind, T: to, X: operand})
	}
	if operand.T != opType {
		return
	}
	var value *Node = d.at(&Node{K: "Binary", Op: op, OpType: opType, L: operand, R: rhs, T: opType})
	for ; i < len(conv); i++ {
		kind, to, _ := strings.Cut(conv[i], ":")
		value = d.at(&Node{K: "Conv", Kind: kind, T: to, X: value})
	}
	if value.T != lhs.T {
		return
	}
	out := &Node{K: "Assign", Lhs: lhs, Rhs: value, T: lhs.T, P: n.P, Implicit: n.Implicit, Parens: n.Parens,
		By: DesugarName}
	tag(out, "B56")
	s.X = out
}
