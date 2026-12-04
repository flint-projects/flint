// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
)

// OrderName is the order pass's name.
const OrderName = "order"

// OrderPass is L14 (compiler-ir.md 2.1, 1.10): Java's evaluation order where a lowered form needs something done
// before its statement. Each statement's expressions are walked in Java's order (JLS 15.7), and in front of the
// statement go, in that order:
//   - B22's and B26's NullCheck of a receiver nulls marked (R8: `if (x is null) throwNullPointerException();`);
//   - B29's temporary for a call's result a call is made on (`auto receiver1 = a.b();`), then its check;
//   - B25's pattern binding (`T t = cast(T) x;`), which is null wherever Java leaves it unassigned.
//
// A check may move in front of its statement only when nothing with an effect is evaluated before it (its own
// arguments included), it isn't in a conditionally evaluated operand, and the statement evaluates its expressions
// once, first (not a loop's condition or update, an else-if's condition or a constructor call's arguments); a B29
// receiver must be the statement's first effect and its call's arguments have none. Where that doesn't hold the form
// is refused, as the body translator refuses it. A statement that is an if's, else's or loop's body without braces
// gets a block to hold what goes before it.
var OrderPass = &Pass{Name: OrderName, Version: 1, Stage: StageJL, Needs: []string{"fir", "nulls", "control"},
	Gives: []string{"order"}, After: []string{NullsName, ControlName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { orderCode(cd, decls) })
		return nil
	}}

func orderCode(cd code, decls Decls) {
	m := cd.member
	if (m.K != "Method" && m.K != "Init") || m.Body == nil {
		// a field's initializer or an enum constant's arguments: nothing can go before them
		for _, root := range codeRoots(m) {
			*root = rewrite(*root, func(n *Node) *Node {
				if n.Facts[nullsFact] != "" {
					return refused(n, keep("null check", "%s in an initializer", symName(n.Sym)), OrderName)
				}
				if n.K == "InstanceOf" && n.Var != nil {
					return refused(n, keep("instanceof pattern", "in an initializer"), OrderName)
				}
				return n
			})
		}
		return
	}
	o := &order{cd: cd, decls: decls, next: nextLocal(m)}
	o.push()
	if m.K == "Method" {
		names := decls.ParamNames(cd.owner, m)
		for i, p := range m.Params {
			d := body.DName(p.Name)
			if i < len(names) && names[i] != "" {
				d = names[i]
			}
			o.declare(d)
		}
	}
	o.block(m.Body)
	o.pop()
}

// nextLocal is the first local symbol number a member doesn't use.
func nextLocal(m *Node) int {
	next := floorOf(m) // a lambda's synthetic method numbers above its enclosing member's locals (B50)
	Walk(m, "", func(_ string, n *Node) bool {
		if n != m && n.K == "Type" {
			return false
		}
		if strings.HasPrefix(n.Local, "L") {
			if i, err := strconv.Atoi(n.Local[1:]); err == nil && i >= next {
				next = i + 1
			}
		}
		return true
	})
	return next
}

type order struct {
	cd        code
	decls     Decls
	scopes    []map[string]bool // the D names visible, by scope
	next      int               // the next free local symbol
	receivers int               // B29's temporaries so far (receiver1, receiver2, ...)
	temps     int               // the generalized B22's temporaries so far (operand1, ...)
	path      []*frame          // the expressions being walked, outermost first

	// the statement being lowered
	hoist   bool
	effects bool
	cond    int
	pre     []*Node
}

func (o *order) push()            { o.scopes = append(o.scopes, map[string]bool{}) }
func (o *order) pop()             { o.scopes = o.scopes[:len(o.scopes)-1] }
func (o *order) declare(d string) { o.scopes[len(o.scopes)-1][d] = true }
func (o *order) visible(d string) bool {
	for _, s := range o.scopes {
		if s[d] {
			return true
		}
	}
	return false
}

func (o *order) refuse(n *Node, r *Refusal) *Node { return refused(n, r, OrderName) }

// block lowers a block's statements in place, each with what goes before it.
func (o *order) block(b *Node) {
	o.push()
	var out []*Node
	for _, s := range b.Stmts {
		out = append(out, o.statement(s, false)...)
	}
	b.Stmts = out
	o.pop()
}

// nested is an if's, else's or loop's body: a statement in a scope of its own, which takes a block when something
// must go before it.
func (o *order) nested(s *Node) *Node {
	if s == nil {
		return nil
	}
	if s.K == "Block" {
		o.block(s)
		return s
	}
	o.push()
	list := o.statement(s, false)
	o.pop()
	if len(list) == 1 {
		return list[0]
	}
	return &Node{K: "Block", Stmts: list, Implicit: true, By: OrderName}
}

// statement lowers one statement: its expressions in Java's order, then its nested statements. noHoist marks a
// statement whose expressions nothing can go before.
func (o *order) statement(s *Node, noHoist bool) []*Node {
	saved := struct {
		hoist, effects bool
		cond           int
		pre            []*Node
	}{o.hoist, o.effects, o.cond, o.pre}
	defer func() { o.hoist, o.effects, o.cond, o.pre = saved.hoist, saved.effects, saved.cond, saved.pre }()
	o.effects, o.cond, o.pre = false, 0, nil
	o.hoist = !noHoist
	switch s.K {
	case "Return", "Throw", "ExprStmt":
		if s.X != nil {
			s.X = o.expr(s.X)
		}
	case "Var":
		if s.Init != nil {
			s.Init = o.expr(s.Init)
		}
		o.declare(s.DName)
	case "If":
		s.Cond = o.expr(s.Cond)
		pre := o.pre
		s.Then = o.nested(s.Then)
		if s.Else != nil {
			if s.Else.K == "If" {
				// an else-if: what must go before its condition makes it an else block (D lays an else-if on
				// the else's line, where nothing can go before it)
				list := o.statement(s.Else, false)
				if len(list) == 1 {
					s.Else = list[0]
				} else {
					s.Else = &Node{K: "Block", Stmts: list, Implicit: true, By: OrderName}
				}
			} else {
				s.Else = o.nested(s.Else)
			}
		}
		o.pre = pre
	case "While", "DoWhile":
		o.hoist = false
		s.Cond = o.expr(s.Cond)
		s.Body = o.nested(s.Body)
	case "For":
		o.hoist = false
		o.push()
		for _, i := range s.Inits {
			o.loopPart(i)
		}
		if s.Cond != nil {
			s.Cond = o.expr(s.Cond)
		}
		for _, u := range s.Update {
			o.loopPart(u)
		}
		s.Body = o.nested(s.Body)
		o.pop()
	case "CtorCall":
		o.hoist = false
		for i := range s.Args {
			s.Args[i] = o.expr(s.Args[i])
		}
	case "Block":
		if contains(s.Rules, "B27") && s.By == ControlName {
			// B27 through the bindings: the lock is the synchronized statement's expression, and its check goes
			// before the block
			if len(s.Stmts) > 0 && s.Stmts[0].K == "Hoist" {
				h := s.Stmts[0]
				h.Init = o.expr(h.Init)
				o.lockCheck(s, h.Init)
			}
		}
		o.block(s)
	case "DSynchronized":
		s.Lock = o.expr(s.Lock)
		o.lockCheck(s, s.Lock)
		o.block(s.Body)
	case "Try":
		o.block(s.Body)
		for _, c := range s.Catches {
			o.push()
			o.declare(c.Var.DName)
			o.block(c.Body)
			o.pop()
		}
		if s.Finally != nil {
			o.block(s.Finally)
		}
	case "Switch":
		s.X = o.expr(s.X)
		for _, c := range s.Cases {
			o.push()
			var out []*Node
			for _, st := range c.Stmts {
				out = append(out, o.statement(st, false)...)
			}
			c.Stmts = out
			o.pop()
		}
	case "ScopeExit":
		if s.By == DesugarName {
			s.Body = o.nested(s.Body) // B54's close on success
		}
	case "Hoist":
		if s.By == DesugarName && s.Init != nil {
			s.Init = o.expr(s.Init) // desugar's temporary (B53) is a statement of its own
		}
		o.declare(s.DName)
	case "DForeach":
		s.X = o.expr(s.X) // evaluated once, before the loop
		o.push()
		o.declare(s.Var.DName)
		s.Body = o.nested(s.Body)
		o.pop()
	case "Labeled":
		list := o.statement(s.Body, false)
		s.Body = list[len(list)-1]
		o.pre = append(o.pre, list[:len(list)-1]...) // what goes before a labelled switch goes before its label
	}
	if len(o.pre) == 0 {
		return []*Node{s}
	}
	for _, p := range o.pre {
		p.Line = s.Line
	}
	return append(o.pre, s)
}

// lockCheck is B27's NullPointerException check of a synchronized statement's lock, in front of the statement, where
// nulls marked it.
func (o *order) lockCheck(s, lock *Node) {
	if s.Facts[nullsFact] != checkB27 {
		return
	}
	delete(s.Facts, nullsFact)
	if len(s.Facts) == 0 {
		s.Facts = nil
	}
	o.check(lock)
}

// loopPart is a for's initializer or update: evaluated with the loop, so nothing can go before it.
func (o *order) loopPart(s *Node) {
	switch s.K {
	case "Var":
		if s.Init != nil {
			s.Init = o.expr(s.Init)
		}
		o.declare(s.DName)
	case "ExprStmt":
		s.X = o.expr(s.X)
	}
}

// movable refuses a check point that can't go in front of its statement: one in a statement that evaluates its
// expressions with a loop or after something else (a loop's condition or update, a constructor call's arguments),
// or in a conditionally evaluated operand. A check after an effect moves too, with what Java evaluated before it in
// temporaries (spill).
func (o *order) movable(what string) *Refusal {
	switch {
	case !o.hoist:
		return Defer("B6", "B22", "null check", "%s in a statement whose check can't go first", what)
	case o.cond > 0:
		return Defer("B6", "B22", "null check", "%s in a conditionally evaluated operand", what)
	}
	return nil
}

// check is a NullCheck of a copy of x, in front of the statement.
func (o *order) check(x *Node) {
	addImport(o.cd.owner, nullHelper, nullHelperQuals)
	o.pre = append(o.pre, &Node{K: "NullCheck", X: implicitCopy(x), Callee: nullHelper, Implicit: true, By: OrderName})
}

// inPlace is B36: a check point that can't go in front of its statement (in a conditionally evaluated operand, a
// loop's condition or update, a constructor call's arguments) is checked where Java evaluates it, when its receiver
// is a variable (a local, a field of this object or a static field, read twice with nothing between):
// `((x is null) ? throwNullPointerException() : x).m()`. D's noreturn helper makes the conditional the receiver's type.
func (o *order) inPlace(n *Node) bool {
	recv := n.Recv
	if recv == nil || !variable(recv) || recv.Parens > 0 {
		return false
	}
	addImport(o.cd.owner, nullHelper, nullHelperQuals)
	null := &Node{K: "Lit", T: sigNull, Implicit: true, By: OrderName}
	test := &Node{K: "Is", L: implicitCopy(recv), R: null, T: "Z", Implicit: true, By: OrderName}
	throw := &Node{K: "DCall", Callee: nullHelper, T: recv.T, Implicit: true, By: OrderName}
	check := &Node{K: "Cond", Cond: test, Then: throw, Else: recv, T: recv.T, P: recv.P, Implicit: true, By: OrderName}
	tag(check, "B36")
	n.Recv = check
	return true
}

// frame is an expression being walked: its operand slots in Java's order, and how many are evaluated.
type frame struct {
	n     *Node
	slots []**Node
	at    int
}

// stable reports whether an operand reads the same after any effect the statement evaluates: a constant, a local or
// parameter (no expression a body passes lower assigns one), this.
func stable(n *Node) bool {
	switch n.K {
	case "Lit", "Local", "This", "DSym":
		return true
	case "Conv":
		return n.DType == "" && stable(n.X)
	}
	return false
}

// spill is the generalized B22 (compiler-ir.md 1.10): a check point after an effect in its statement. Every operand
// Java has evaluated before it (each enclosing expression's operands left of the one being evaluated, outermost
// first, which is Java's order) moves in front of the statement into a temporary, unless it reads the same whenever
// it is read; the check then goes after them. A compound assignment's variable is read before its operand, so a
// field's isn't moved.
func (o *order) spill(at *Node) *Refusal {
	for _, f := range o.path {
		for j := 0; j < f.at; j++ {
			slot := f.slots[j]
			switch f.n.K {
			case "Assign", "CompoundAssign":
				if slot == &f.n.Lhs {
					if f.n.K == "CompoundAssign" && !stable(f.n.Lhs) {
						return Defer("B6", "B9", "null check", "%s after an effect, under a compound assignment of "+
							"a field", symName(at.Sym))
					}
					continue // the variable assigned, not a value read
				}
			}
			if stable(*slot) {
				continue
			}
			v := *slot
			o.temps++
			name := "operand" + strconv.Itoa(o.temps)
			for o.visible(name) {
				name += "_"
			}
			local := "L" + strconv.Itoa(o.next)
			o.next++
			init := v
			parens := init.Parens
			init.Parens = 0
			o.pre = append(o.pre, &Node{K: "Hoist", Local: local, DName: name, Init: init, Implicit: true, By: OrderName})
			tag(o.pre[len(o.pre)-1], "B22")
			*slot = &Node{K: "Local", Local: local, T: v.T, Implicit: true, By: OrderName, Parens: parens}
		}
	}
	o.effects = false
	return nil
}

// walk evaluates a node's operands in Java's order, as one frame of the path.
func (o *order) walk(n *Node, slots []**Node, each func(i int)) {
	f := &frame{n: n, slots: slots}
	o.path = append(o.path, f)
	for i, slot := range slots {
		f.at = i
		if each != nil {
			each(i)
		}
		*slot = o.expr(*slot)
		if each != nil {
			each(-1 - i)
		}
	}
	f.at = len(slots)
}

func (o *order) leave() { o.path = o.path[:len(o.path)-1] }

// expr walks an expression in Java's evaluation order, placing what must go before its statement.
func (o *order) expr(n *Node) *Node {
	if n == nil || n.K == "Refused" {
		return n
	}
	switch n.K {
	case "Lambda", "SwitchExpr", "MethodRef":
		return n
	}
	rule := ""
	if n.Facts != nil {
		rule = n.Facts[nullsFact]
	}
	switch {
	case rule == checkB29 || rule == checkB29Value:
		return o.chained(n, rule == checkB29)
	case n.K == "InstanceOf" && n.Var != nil:
		return o.binding(n)
	}
	slots := evalOrder(n)
	var each func(int)
	if (n.K == "Binary" && (n.Op == "&&" || n.Op == "||")) || n.K == "Cond" {
		// the right operand, or both branches, are evaluated conditionally
		last := len(slots) - 1
		each = func(i int) {
			switch i {
			case 1:
				o.cond++
			case -1 - last:
				o.cond--
			}
		}
	}
	before := false
	if n.K == "DCall" || n.K == "Access" {
		each = func(i int) {
			if i == -1 && n.Recv != nil {
				before = o.effects // after the receiver
			}
		}
		if n.Recv == nil {
			before = o.effects
		}
	}
	o.walk(n, slots, each)
	defer o.leave()
	switch {
	case rule == checkB22:
		if r := o.movable(symName(n.Sym)); r != nil {
			if !o.inPlace(n) {
				return o.refuse(n, r)
			}
			break
		}
		if before || o.effects {
			if r := o.spill(n); r != nil {
				return o.refuse(n, r)
			}
		}
		o.check(n.Recv)
	case rule == checkB26:
		if r := o.movable(symName(n.Sym)); r != nil {
			if !o.inPlace(n) {
				return o.refuse(n, r)
			}
			break
		}
		if o.effects {
			if r := o.spill(n); r != nil {
				return o.refuse(n, r)
			}
		}
		o.check(n.Recv)
	}
	if effect(n) {
		o.effects = true
	}
	if n.Facts != nil {
		delete(n.Facts, nullsFact)
		if len(n.Facts) == 0 {
			n.Facts = nil
		}
	}
	if n.K == "Unary" && n.Op == "!" && n.X.K == "Is" && n.X.By == OrderName {
		return notNull(n) // !(t !is null) of B25's binding: `t is null`, as operators writes it of a variable
	}
	return n
}

// effect reports whether evaluating a node (after its operands) has an effect the translator orders by: a call of a
// Java method (not B21's and B24's String forms, nor B31's dup), an object creation, an assignment or update, B20's
// division helpers and a NullPointerException thrown.
func effect(n *Node) bool {
	switch n.K {
	case "DCall":
		if n.Sym != "" {
			return true
		}
		switch n.Callee {
		case "idiv", "irem", "ldiv", "lrem", nullHelper, "javaCharAt":
			return true
		}
		if strings.HasPrefix(n.Callee, LibraryCast+"!") {
			return true // a downcast's ClassCastException
		}
	case "Access", "New", "DNew", "Assign", "CompoundAssign", "IncDec", "CheckedIndex", "ArrayGet":
		return true
	case "NewArray":
		return len(n.Dims) > 0 // B31's checkSize
	}
	return false
}

// chained is B29: the receiver call moves in front of the statement into a temporary (Java evaluates it first), with
// its check after it. What Java evaluated before the receiver call goes into temporaries first, and the call's
// arguments too when they have an effect (spill).
func (o *order) chained(n *Node, check bool) *Node {
	what := symName(n.Sym) + "()"
	switch {
	case !o.hoist || o.cond > 0:
		return o.refuse(n, Defer("B6", "B29", "chained call", "%s where its receiver can't move first", what))
	case o.effects:
		if r := o.spill(n); r != nil {
			return o.refuse(n, r)
		}
	}
	inner := o.expr(n.Recv)
	if inner.K == "Refused" {
		n.Recv = inner
		return n
	}
	o.receivers++
	name := "receiver" + strconv.Itoa(o.receivers)
	for o.visible(name) {
		name += "_"
	}
	local := "L" + strconv.Itoa(o.next)
	o.next++
	o.pre = append(o.pre, &Node{K: "Hoist", Local: local, DName: name, Init: inner, Implicit: true, By: OrderName})
	n.Recv = &Node{K: "Local", Local: local, T: inner.T, Implicit: true, By: OrderName}
	o.effects = false
	slots := []**Node{&n.Recv}
	for i := range n.Args {
		slots = append(slots, &n.Args[i])
	}
	f := &frame{n: n, slots: slots, at: 1}
	o.path = append(o.path, f)
	for i := range n.Args {
		f.at = 1 + i
		n.Args[i] = o.expr(n.Args[i])
	}
	f.at = len(slots)
	if o.effects {
		if r := o.spill(n); r != nil {
			o.leave()
			return o.refuse(n, r)
		}
	}
	o.leave()
	if check {
		o.check(n.Recv)
	}
	o.effects = true
	delete(n.Facts, nullsFact)
	if len(n.Facts) == 0 {
		n.Facts = nil
	}
	return n
}

// binding is B25's pattern `x instanceof T t`: t is declared before the statement as `T t = cast(T) x;` (a cast
// has no effect, so it can move there) and the test is `t !is null`; t is null wherever Java leaves it unassigned.
func (o *order) binding(n *Node) *Node {
	x := o.expr(n.X)
	if x.K == "Refused" {
		n.X = x
		return n
	}
	if !o.hoist {
		return o.refuse(n, Defer("B6", "B25", "instanceof pattern", "in a statement whose declaration can't go first"))
	}
	v := n.Var
	cast := &Node{K: "DynCast", Type: n.Type, DType: n.DType, X: x, T: n.Type, Implicit: true, By: OrderName}
	o.pre = append(o.pre, &Node{K: "Hoist", Local: v.Local, DName: v.DName, DType: n.DType, Type: n.Type, Init: cast,
		P: v.P, Implicit: true, By: OrderName})
	o.declare(v.DName)
	ref := &Node{K: "Local", Local: v.Local, T: n.Type, Implicit: true}
	null := &Node{K: "Lit", T: sigNull, Implicit: true}
	is := &Node{K: "Is", L: ref, R: null, Neg: true, T: "Z", P: n.P, Implicit: n.Implicit, By: OrderName}
	is.Rules = append(is.Rules, n.Rules...)
	return keepParens(n, is)
}
