// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
)

// B6's statements in the control pass (compiler-ir.md 1.12): synchronized blocks and methods (B27), try, catch and
// finally (B28) and the switch on an integral value (B15), as the body translator writes them.

// The JVM's monitor instructions, bound as `java.lang.Object#monitorenter()` and `#monitorexit()` in
// api/port-plan/engine-bindings.json ($0 is the object): B27 enters the object's Flint monitor through them.
const (
	monitorEnterSym = "M:java.lang.Object.monitorenter()V"
	monitorExitSym  = "M:java.lang.Object.monitorexit()V"
)

// monitorBound is the engine bindings of monitorenter and monitorexit, or nil when either has none: B27 then writes
// D's synchronized statement. A row that doesn't resolve (its D module isn't in the tree) refuses the form, as the
// translator refuses it.
func monitorBound(owner *Node, decls Decls) (enter, exit *CalleeFact, refusal *Refusal) {
	for _, sym := range []string{monitorEnterSym, monitorExitSym} {
		f, r := decls.Callee(owner, sym, "this")
		switch {
		case r != nil && r.Form == "engine binding":
			return nil, nil, r
		case r != nil || f.Template == "":
			return nil, nil, nil
		case sym == monitorEnterSym:
			enter = f
		default:
			exit = f
		}
	}
	return enter, exit, nil
}

// monitorCall is a binding's call on the object: `enterSynchronized(x)`.
func (c *control) monitorCall(f *CalleeFact, sym string, object *Node) *Node {
	for _, imp := range f.Imports {
		addImportEntry(c.cd.owner, imp)
	}
	if c.cd.library && object != nil && object.K != "This" && !(object.K == "DSym" && object.Callee == "this") {
		// ADR-038 decision 2: the monitor engine takes a D Object; an interface or type variable reaches it through
		// the root class's dynamic cast
		object = toObject(c.cd, c.decls, object, ControlName)
	}
	call := &Node{K: "DCall", Sym: sym, Callee: f.D, Text: f.Template, Recv: object, T: "V", Implicit: true,
		By: ControlName}
	tag(call, "B27")
	st := &Node{K: "ExprStmt", X: call, Implicit: true, By: ControlName}
	return st
}

// enterMonitor are B27's first statements through the bindings: enter the object, and leave it when the scope exits,
// however it exits.
func (c *control) enterMonitor(enter, exit *CalleeFact, object func() *Node) []*Node {
	leave := &Node{K: "ScopeExit", Body: c.monitorCall(exit, monitorExitSym, object()), Implicit: true,
		By: ControlName}
	tag(leave, "B27")
	return []*Node{c.monitorCall(enter, monitorEnterSym, object()), leave}
}

func thisOf(owner *Node) *Node {
	return &Node{K: "DSym", Callee: "this", T: typeSig(owner), Implicit: true, By: ControlName}
}

// synchronizedMethod is B27 for a `synchronized` method: its lowered body runs holding the object's monitor, entered
// through the bindings, else inside D's `synchronized (this)`. A static one is refused: D's equivalent locks
// typeid(C), a convention no hand port has set.
func (c *control) synchronizedMethod(m *Node) {
	if contains(m.Mods, "static") {
		m.Body.Stmts = append([]*Node{c.refuse(m.Body, keep6("static synchronized method",
			"D's equivalent locks typeid(C)"))}, m.Body.Stmts...)
		return
	}
	c.list(m.Body)
	if FirstRefusal(m) != nil {
		return
	}
	enter, exit, r := monitorBound(c.cd.owner, c.decls)
	if r != nil {
		m.Body.Stmts = append([]*Node{c.refuse(m.Body, r)}, m.Body.Stmts...)
		return
	}
	if enter != nil {
		m.Body.Stmts = append(c.enterMonitor(enter, exit, func() *Node { return thisOf(c.cd.owner) }),
			m.Body.Stmts...)
		return
	}
	inner := &Node{K: "Block", Stmts: m.Body.Stmts, Implicit: true, By: ControlName}
	sync := &Node{K: "DSynchronized", Lock: &Node{K: "This", T: typeSig(c.cd.owner), Implicit: true, By: ControlName},
		Body: inner, Implicit: true, By: ControlName}
	tag(sync, "B27")
	m.Body.Stmts = []*Node{sync}
}

// synchronized is B27's `synchronized (x) { ... }`. The lock is this or a variable holding a class reference (not
// R23's Any, nor a String or an array); nulls marked its check, which order places before the statement. Through
// the bindings the block is `{ auto monitor = x; enterSynchronized(monitor); scope (exit) exitSynchronized(monitor);
// ... }` (Java evaluates the lock once, so the exit leaves the object the block entered); without them it is D's
// `synchronized (x) { ... }`.
func (c *control) synchronized(n *Node) *Node {
	lock := n.Lock
	if lock.K == "Refused" {
		return lock
	}
	if lock.K == "This" && lock.Depth == 0 && c.throwableUnlocked() {
		tag(n, "R8") // Q11a: a throwable's synchronized (this) is its block alone
		return c.stmt(n.Body)
	}
	switch {
	case lock.K == "This" && lock.Depth == 0:
	case lock.K == "This" && lock.Depth == 1 && (c.cd.owner.Nesting == "inner" || c.cd.owner.By == DesugarName):
		// B48's this.outer, or B49's outer_ in a local or anonymous class
		// B48: an enclosing instance (`synchronized (Outer.this)`), D's this.outer, evaluated once like a variable
	case (variable(lock) || (lock.K == "GetField" && contains(lock.Rules, "B26"))) && classType(lock.T) &&
		!isAny(c.cd, c.decls, lock) && boxes[lock.T] == "":
	case isAny(c.cd, c.decls, lock):
		return c.refuse(n, keep6("synchronized", "on R23's Any (%s)", symName(lock.Sym)))
	default:
		return c.refuse(n, keep6("synchronized", "on a %s of %s", lock.K, lock.T))
	}
	body := c.stmt(n.Body)
	if body.K == "Refused" {
		return body
	}
	enter, exit, r := monitorBound(c.cd.owner, c.decls)
	if r != nil {
		return c.refuse(n, r)
	}
	if enter != nil {
		object := func() *Node { return thisOf(c.cd.owner) }
		var stmts []*Node
		if lock.K != "This" || lock.Depth > 0 {
			name := c.monitors[n]
			local := "L" + strconv.Itoa(c.nextLocal())
			hoist := &Node{K: "Hoist", Local: local, DName: name, Init: lock, Implicit: true, By: ControlName}
			stmts = append(stmts, hoist)
			object = func() *Node { return &Node{K: "Local", Local: local, T: lock.T, Implicit: true, By: ControlName} }
		}
		stmts = append(stmts, c.enterMonitor(enter, exit, object)...)
		out := &Node{K: "Block", Stmts: append(stmts, body.Stmts...), P: n.P, Implicit: n.Implicit, By: ControlName,
			Facts: n.Facts}
		tag(out, "B27")
		return out
	}
	out := &Node{K: "DSynchronized", Lock: lock, Body: body, P: n.P, Implicit: n.Implicit, By: ControlName,
		Facts: n.Facts}
	tag(out, "B27")
	return out
}

// nextLocal is the next local symbol the member doesn't use.
func (c *control) nextLocal() int {
	if c.next == 0 {
		c.next = nextLocal(c.cd.member)
	}
	c.next++
	return c.next - 1
}

// try is B28: try, catch and finally as D writes them. A catch names one Throwable class (a multi-catch is
// desugar's), not Error or Throwable, whose D counterparts skip cleanup; `catch (Exception e)` is D's Exception. A
// finally block may not jump out, which D forbids; try-with-resources is desugar's.
func (c *control) try(n *Node) *Node {
	if len(n.Resources) > 0 {
		return c.refuse(n, Defer("B6", "B28", "try-with-resources", ""))
	}
	tag(n, "B28")
	n.Body = c.stmt(n.Body)
	for _, cc := range n.Catches {
		if len(cc.Types) != 1 {
			return c.refuse(n, Defer("B6", "B28", "multi-catch", ""))
		}
		switch t := cc.Types[0]; t {
		case "Ljava/lang/Throwable;", "Ljava/lang/Error;":
			return c.refuse(n, keep6("catch", "of %s", t))
		case "Ljava/lang/Exception;":
			cc.Var.DType = "Exception"
		default:
			d, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, t)
			if r != nil {
				return c.refuse(n, r)
			}
			for _, imp := range imports {
				addImportEntry(c.cd.owner, imp)
			}
			cc.Var.DType = d
		}
		cc.Var.DName = c.names[cc.Var.Local]
		cc.Body = c.stmt(cc.Body)
	}
	if n.Finally != nil {
		jump := false
		Walk(n.Finally, "", func(_ string, x *Node) bool {
			switch x.K {
			case "Return", "Break", "Continue", "Throw":
				jump = true
			}
			return !jump
		})
		if jump {
			return c.refuse(n, keep6("a jump in finally", "D forbids leaving a finally block"))
		}
		n.Finally = c.stmt(n.Finally)
	}
	return n
}

// switchInt is B15: a switch on an int, short, byte or char value (a long is not a Java selector). Each case label is
// an integral or char literal, possibly negated, in decimal; a named constant is refused for now. Java falls through
// from a case that doesn't end in a jump, which D spells `goto case;` (or `goto default;` before a default); D also
// requires a default, which breaks when Java has none. A local declared directly in a case group is refused.
func (c *control) switchInt(n *Node) *Node {
	x := n.X
	if x.K == "Refused" {
		return x
	}
	tag(n, "B15")
	condition(x)
	if t := javaType(x); t != "I" {
		if !isIntegral(t) || t == "J" {
			return c.refuse(n, keep6("switch", "on %s", t))
		}
		n.X = &Node{K: "Cast", Kind: "primitive", Type: "I", DType: "int", X: x, T: "I", Implicit: true, By: ControlName}
	}
	return c.cases(n, func(l *Node) (*Node, *Refusal) {
		v, ok := caseConstant(l)
		if !ok {
			v, ok = foldedLabel(l)
		}
		if !ok {
			return nil, keep6("switch label", "not an integral literal")
		}
		return &Node{K: "DSym", Callee: v, T: "I", P: l.P, Implicit: l.Implicit, By: ControlName}, nil
	})
}

// switchOn is a switch on a String (B40) or on an enum whose D type is an enum (B42): D switches on both. A String
// label is a literal, as D requires; a null String selects like "" (R26), where Java throws NullPointerException. An
// enum label is the constant, spelled by calls through its row; a D enum value is never null.
func (c *control) switchOn(n *Node) *Node {
	x := n.X
	if x.K == "Refused" {
		return x
	}
	condition(x)
	if n.Kind == "string" {
		tag(n, "B15", "B40")
		addAdapted(c.cd, "R26")
		return c.cases(n, func(l *Node) (*Node, *Refusal) {
			if l.K != "Lit" || l.T != sigString {
				return nil, keep6("switch label", "not a String literal")
			}
			return l, nil
		})
	}
	if !c.decls.ValueType(x.T) {
		return c.refuse(n, keep6("switch", "on an enum whose D type is a class: %s", x.T))
	}
	tag(n, "B15", "B42")
	return c.cases(n, func(l *Node) (*Node, *Refusal) {
		if l.K != "GetStatic" || (l.Callee == "" && l.DName == "") {
			return nil, keep6("switch label", "not an enum constant")
		}
		return l, nil
	})
}

// cases lowers a switch's cases: each label through label, Java's fall-through made explicit, and the default D
// requires.
func (c *control) cases(n *Node, label func(*Node) (*Node, *Refusal)) *Node {
	hasDefault := false
	for i, cs := range n.Cases {
		if cs.Arrow || cs.Guard != nil || cs.Body != nil {
			return c.refuse(n, keep6("switch rule", "a guarded case"))
		}
		for j, l := range cs.Labels {
			switch {
			case l.K == "Default":
				hasDefault = true
			case l.K == "Refused":
				return l // the label's own refusal is the first
			case l.K == "TypePattern":
				return c.refuse(n, keep6("switch pattern", ""))
			default:
				out, r := label(l)
				if r != nil {
					return c.refuse(n, r)
				}
				cs.Labels[j] = out
			}
		}
		for _, s := range cs.Stmts {
			if s.K == "Var" {
				return c.refuse(n, keep6("switch-group local", "a local declared in a switch group"))
			}
		}
		var out []*Node
		for _, s := range cs.Stmts {
			if l := c.stmt(s); l != nil {
				out = append(out, l)
			}
		}
		cs.Stmts = out
		last := i == len(n.Cases)-1
		switch {
		case len(cs.Stmts) == 0 && !last:
			// labels sharing the next case's statements: D's case list falls through an empty case
		case len(cs.Stmts) == 0 || !jumps(cs.Stmts[len(cs.Stmts)-1]):
			var jump *Node
			switch {
			case last:
				jump = &Node{K: "Break"}
			case defaultFirst(n.Cases[i+1]):
				jump = &Node{K: "GotoDefault"}
			default:
				jump = &Node{K: "GotoCase"}
			}
			jump.Implicit, jump.By = true, ControlName
			cs.Stmts = append(cs.Stmts, jump)
		}
	}
	if !hasDefault {
		brk := &Node{K: "Break", Implicit: true, By: ControlName}
		n.Cases = append(n.Cases, &Node{K: "Case", Labels: []*Node{{K: "Default", Implicit: true, By: ControlName}},
			Stmts: []*Node{brk}, Implicit: true, By: ControlName})
	}
	return n
}

// labeled is B38: a label on a loop or a switch, which D's `break label;` and `continue label;` leave or continue
// as Java's do. A label on any other statement is refused: D's labelled break leaves only a loop or a switch.
func (c *control) labeled(n *Node) *Node {
	switch n.Body.K {
	case "Block":
		return c.labeledBlock(n) // B55
	case "While", "DoWhile", "For", "ForEach", "Switch":
	default:
		return c.refuse(n, keep6("labeled statement", "%s on a %s", n.Label, n.Body.K))
	}
	c.uniqueLabel(n)
	body := c.stmt(n.Body)
	if body.K == "Refused" {
		return body
	}
	n.Body = body
	tag(n, "B38")
	return n
}

// forEach is B37: Java's for-each over an array is D's `foreach (T x; a)`, which evaluates the array once and
// iterates its elements in order with x a copy of each; a null D array is empty, so the loop runs no times where Java
// throws NullPointerException (R26). The variable's type must be the element type (javac converts nothing). A for-each
// over an Iterable needs iterator(), hasNext() and next() through the facts and is refused.
func (c *control) forEach(n *Node) *Node {
	x := n.X
	if x.K == "Refused" {
		return x
	}
	if n.Over != "array" || !isArray(x.T) {
		return c.refuse(n, keep6("for-each", "over an Iterable"))
	}
	if x.T[1:] != n.Var.Type {
		return c.refuse(n, keep6("for-each", "of %s as %s (a conversion per element)", x.T[1:], n.Var.Type))
	}
	d, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, n.Var.Type)
	if r != nil {
		return c.refuse(n, r)
	}
	for _, imp := range imports {
		addImportEntry(c.cd.owner, imp)
	}
	v := n.Var
	v.DType, v.DName = d, c.names[v.Local]
	body := c.stmt(n.Body)
	if body.K == "Refused" {
		return body
	}
	addAdapted(c.cd, "R26")
	out := &Node{K: "DForeach", Var: v, X: x, Body: body, P: n.P, Line: n.Line, Implicit: n.Implicit, By: ControlName}
	tag(out, "B10", "B37")
	return out
}

// javaType is an expression's type before javac's widening and unboxing conversions.
func javaType(x *Node) string {
	for x.K == "Conv" && x.Kind == "widen" && x.Parens == 0 {
		x = x.X
	}
	return x.T
}

// defaultFirst reports whether a case's first label is default.
func defaultFirst(cs *Node) bool {
	return len(cs.Labels) > 0 && cs.Labels[0].K == "Default"
}

// caseConstant is a case label as the translator writes it: an integral or char literal (not a long), possibly
// negated, as a decimal int.
func caseConstant(l *Node) (string, bool) {
	for l.K == "Conv" && l.Kind == "widen" {
		l = l.X
	}
	switch l.K {
	case "Lit":
		// javac folds a negated literal into one (its span covers the minus)
		switch l.T {
		case "I", "S", "B", "C":
			v, err := strconv.ParseInt(l.C, 10, 64)
			if err != nil {
				return "", false
			}
			if v == -2147483648 {
				return "int.min", true
			}
			return strconv.FormatInt(v, 10), true
		}
	case "Unary":
		if l.Op != "-" {
			return "", false
		}
		if v, ok := caseConstant(l.X); ok && !strings.HasPrefix(v, "-") && v != "int.min" {
			return "-" + v, true
		}
	}
	return "", false
}

// foldedLabel is a case label javac folded to a constant (a named constant or a constant expression: JLS 15.29), in
// decimal: the value D switches on, as the label's own expression would compute it (B15).
func foldedLabel(l *Node) (string, bool) {
	switch l.T {
	case "I", "S", "B", "C":
	default:
		return "", false
	}
	v, err := strconv.ParseInt(l.C, 10, 64)
	if l.C == "" || err != nil {
		return "", false
	}
	if v == -2147483648 {
		return "int.min", true
	}
	return strconv.FormatInt(v, 10), true
}

// uniqueLabel gives a loop's or switch's label a D name no earlier label of the member has: Java may reuse a label
// after its statement ends, D's labels are the function's (J2ObjC's LabelRewriter renames the same way). The breaks
// and continues that name it follow (B38).
func (c *control) uniqueLabel(n *Node) {
	if c.used == nil {
		c.used = map[string]bool{}
	}
	name := n.Label
	for i := 2; c.used[name]; i++ {
		name = n.Label + "_" + strconv.Itoa(i)
	}
	c.used[name] = true
	if name == n.Label {
		return
	}
	old := n.Label
	Walk(n.Body, "", func(_ string, x *Node) bool {
		switch x.K {
		case "Type", "LocalClass":
			return false
		case "Labeled":
			return x.Label != old
		case "Break", "Continue":
			if x.Label == old {
				x.Label = name
			}
		}
		return true
	})
	n.Label = name
}
