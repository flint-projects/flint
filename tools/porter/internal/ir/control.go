// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"sort"

	"flint/tools/porter/internal/body"
)

// ControlName is the control pass's name.
const ControlName = "control"

// ControlPass is L13 (compiler-ir.md 2.1). B4 builds the part its expressions need to stand in: return (B1),
// if/else (B7), local variables (B8: D names, with a trailing underscore where D forbids the shadowing Java allows,
// and D types from the declaration facts), while, do, for, break and continue (B10). javac's implicit super() of a
// constructor is D's implicit one. The other statements are B5's (throw, this(...) and super(...)) and B6's
// (switch, try, synchronized, labels, for-each, assert, local classes): until then they are refused with the rule
// that will take them.
var ControlPass = &Pass{Name: ControlName, Version: 1, Stage: StageJL, Needs: []string{"fir", "calls"},
	Gives: []string{"control"}, After: []string{CallsName, ArraysName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { controlCode(cd, decls) })
		return nil
	}}

func controlCode(cd code, decls Decls) {
	sc := &scopes{decls: decls, cd: cd}
	sc.walk(func(n *Node, _ *scopes) *Node { return n })
	cd.library = libMode(decls) // ADR-038 decision 2: Object is the compiled root class
	c := &control{cd: cd, decls: decls, names: sc.names, monitors: sc.monitors}
	switch m := cd.member; m.K {
	case "Method":
		if m.Body == nil {
			return
		}
		names := decls.ParamNames(cd.owner, m)
		for i, p := range m.Params {
			if i < len(names) && names[i] != "" {
				p.DName = names[i]
			}
		}
		if contains(m.Mods, "synchronized") && !c.throwableUnlocked() {
			c.synchronizedMethod(m)
			return
		}
		c.list(m.Body)
	case "Init":
		if m.Body != nil {
			c.list(m.Body)
		}
	}
}

type control struct {
	cd       code
	decls    Decls
	names    map[string]string // each local's D name
	monitors map[*Node]string  // B27: the D name of each synchronized block's monitor local
	next     int               // the next free local symbol, once one is needed
	used     map[string]bool   // B55: the D labels the member's labelled blocks end at
}

func (c *control) refuse(n *Node, r *Refusal) *Node { return refused(n, r, ControlName) }

// list lowers a block's statements in place; a statement that lowers to nothing goes.
func (c *control) list(b *Node) {
	var out []*Node
	for _, s := range b.Stmts {
		if l := c.stmt(s); l != nil {
			out = append(out, l)
		}
	}
	b.Stmts = out
}

// condition is a statement's condition: javac's own parentheses around it are the statement's syntax.
func condition(n *Node) {
	if n != nil && n.Parens > 0 {
		n.Parens--
	}
}

func (c *control) stmt(n *Node) *Node {
	switch n.K {
	case "Refused", "Empty":
		return n
	case "Goto":
		return n // B55's, made by labeledBlock
	case "ScopeExit":
		if n.By == DesugarName {
			n.Body = c.stmt(n.Body) // B54's close on success
			return n
		}
		return c.refuse(n, Refuse("statement "+n.K, ""))
	case "Hoist", "NullCheck":
		if n.By == DesugarName {
			if n.K == "NullCheck" {
				addImport(c.cd.owner, nullHelper, nullHelperQuals)
			}
			return n // made by desugar (B52, B53): its expression is lowered, its name the scopes'
		}
		return c.refuse(n, Refuse("statement "+n.K, ""))
	case "Block":
		c.list(n)
	case "Var":
		return c.local(n)
	case "ExprStmt":
		switch n.X.K {
		case "Assign", "CompoundAssign", "IncDec", "Refused", "DCall", "Access":
		case "Call": // a call left is one an operand refused: the operand's refusal is the first
		case "New":
			if n.X.DType != "" {
				return c.refuse(n, keep("new as a statement", ""))
			}
		default:
			return c.refuse(n, Refuse("expression statement", "%s", n.X.K))
		}
	case "If":
		if n.By == CallsName {
			return n // B18's check, made by calls
		}
		tag(n, "B7")
		condition(n.Cond)
		n.Then = c.stmt(n.Then)
		if n.Else != nil {
			n.Else = c.stmt(n.Else)
		}
	case "While":
		tag(n, "B10")
		condition(n.Cond)
		n.Body = c.stmt(n.Body)
	case "DoWhile":
		tag(n, "B10")
		condition(n.Cond)
		if n.Body.K != "Block" {
			return c.refuse(n, Refuse("do", "a do body that is not a block"))
		}
		n.Body = c.stmt(n.Body)
	case "For":
		tag(n, "B10")
		if len(n.Inits) > 1 && !c.cd.library {
			return c.refuse(n, Refuse("for with several initializers", ""))
		}
		for i, s := range n.Inits {
			n.Inits[i] = c.stmt(s)
		}
		if len(n.Inits) > 1 {
			// CL87: Java's `for (int i = 0, n = a.length; ...)` is D's one declaration of several variables of one type
			// (each initialized in order, as Java's are); `for (i = 0, j = n; ...)` is a comma expression, which D
			// evaluates left to right
			if r := severalInits(n.Inits); r != nil {
				return c.refuse(n, r)
			}
		}
		for i, s := range n.Update {
			n.Update[i] = c.stmt(s)
		}
		n.Body = c.stmt(n.Body)
	case "Break", "Continue":
		if n.Label != "" {
			tag(n, "B38") // its label names a loop or a switch, or the Labeled was refused
		}
		tag(n, "B10")
	case "Return":
		tag(n, "B1")
	case "CtorCall":
		if n.By == CallsName || refusedChild(n) {
			return n // B23, lowered by calls; or an argument's refusal, which is the first
		}
		if n.Implicit && n.Kind == "super" && len(n.Args) == 0 {
			if c.decls.Throwable(c.cd.owner) {
				return c.refuse(n, Defer("B5", "B23", "Throwable constructor without this(...) or super(...)",
					"R8's file and line"))
			}
			return nil // D calls the base's default constructor, as javac's implicit super() does
		}
		return c.refuse(n, Defer("B5", "B23", n.Kind+"(...)", "%s", n.Sym))
	case "Throw":
		if n.By == CallsName {
			return n // B18's NullPointerException, made by calls
		}
		return c.throw(n)
	case "Try":
		return c.try(n)
	case "Switch":
		switch n.Kind {
		case "int", "char":
			return c.switchInt(n)
		case "string", "enum":
			return c.switchOn(n)
		}
		return c.refuse(n, keep6("switch", "%s", n.Kind))
	case "Synchronized":
		return c.synchronized(n)
	case "Labeled":
		return c.labeled(n)
	case "ForEach":
		return c.forEach(n)
	case "LocalClass":
		if n.By == DesugarName {
			return n // B50's class: its members were lowered with it
		}
		if r := supertypesD(c.cd, c.decls, n.Decl); r != nil {
			return c.refuse(n, r)
		}
		if f := n.Facts; f[DesugarName+".form"] != "" {
			// B49's refusal, with its own form and slice (a refusal inside a method is that method's first)
			return c.refuse(n, &Refusal{Form: f[DesugarName+".form"], Detail: f[DesugarName], Rule: f[DesugarName+".rule"],
				Slice: f[DesugarName+".slice"]})
		}
		return c.refuse(n, Defer("B6", "R13", "local class", ""))
	case "Yield":
		return c.refuse(n, Defer("B6", "B15", "yield", ""))
	default:
		return c.refuse(n, Refuse("statement "+n.K, ""))
	}
	return n
}

// caught reports whether a local is a catch clause's variable (never null: Java's rethrow needs no check).
func (c *control) caught(local string) bool {
	found := false
	Walk(c.cd.member, "", func(_ string, n *Node) bool {
		if n.K == "Catch" && n.Var != nil && n.Var.Local == local {
			found = true
		}
		return !found && n.K != "Type"
	})
	return found
}

// severalInits is CL87's check of a for's initializers: all declarations of one D type, or all expression statements.
func severalInits(inits []*Node) *Refusal {
	for _, s := range inits {
		switch {
		case s.K == "Refused":
			return nil // its own refusal is the loop's first
		case s.K != inits[0].K || s.K != "Var" && s.K != "ExprStmt":
			return Refuse("for with several initializers", "a %s and a %s", inits[0].K, s.K)
		case s.K == "Var" && (s.DType == "" || s.DType != inits[0].DType):
			return Refuse("for with several initializers", "of D types %s and %s", inits[0].DType, s.DType)
		}
	}
	return nil
}

// throw is B11: `throw new X(...)` of the constructor javac chose (calls spelled it), or the rethrow of a caught
// exception held in a local.
func (c *control) throw(n *Node) *Node {
	tag(n, "B11")
	switch x := n.X; {
	case x.K == "Refused":
	case x.K == "New" && x.Parens == 0: // without its D type, an operand refused
	case x.K == "Local" && classType(x.T) && x.Parens == 0 && !(c.cd.library && !c.caught(x.Local)):
	case c.cd.library && classType(x.T) && (x.K == "Local" || x.K == "DCall" || x.K == "Access" || x.K == "GetField" ||
		x.K == "GetStatic" || x.K == "Cast" || x.K == "Cond"):
		// CL84: the throwable a call, a field, a cast, a conditional, a parameter or a local other than a catch
		// clause's gives (a factory's, Pattern's `error(...)`, CertStore#handleException's `throw e` of its
		// parameter); Java's `throw null` is a NullPointerException, which the tree's runtime throws for
		// a null value (D's `throw null` dereferences it)
		addImport(c.cd.owner, "javaRequireNonNull", nullHelperQuals)
		n.X = &Node{K: "DCall", Callee: "javaRequireNonNull", Args: []*Node{x}, T: x.T, P: x.P, Implicit: true,
			By: ControlName, Rules: []string{"B11"}}
		tag(n, "R8")
	default:
		return c.refuse(n, keep("throw", "of a %s, not a new Throwable", x.K))
	}
	return n
}

// local is B8: one D declaration per Java declarator, named as the scopes named it, typed from the facts.
func (c *control) local(n *Node) *Node {
	tag(n, "B8")
	if n.By == DesugarName && n.DType != "" {
		n.DName = c.names[n.Local] // desugar's own D type (B54's Exception)
		return n
	}
	d, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, n.Type)
	if r != nil {
		return c.refuse(n, r)
	}
	for _, imp := range imports {
		addImportEntry(c.cd.owner, imp)
	}
	n.DType = d
	n.DName = c.names[n.Local]
	if genericSig(n.Type) {
		tag(n, "B43") // R27: a type variable's or a generic type's local
	}
	return n
}

// ---- scopes: the D names of locals, as the translator gives them ----

// scopes walks a member's statements in the translator's order with its scopes, so a local's D name and the D
// names visible at each expression are the translator's: D forbids a local to shadow another in an enclosing
// scope, so a clash (with a parameter R11 or R19 renamed) takes a trailing underscore.
type scopes struct {
	decls    Decls
	cd       code
	stack    []map[string]string // per scope: local symbol -> D name
	names    map[string]string   // every local's D name
	targets  map[*Node]bool      // assignment targets: written, not read (no B3)
	monitors map[*Node]string    // B27: each synchronized block's monitor local, through the bindings
	bound    int                 // 1 when the monitor bindings exist, -1 when not, 0 before the first question
	f        func(*Node, *scopes) *Node
}

// visible reports whether a local or parameter in scope has the D name d.
func (s *scopes) visible(d string) bool {
	for _, sc := range s.stack {
		for _, name := range sc {
			if name == d {
				return true
			}
		}
	}
	return false
}

func (s *scopes) push() { s.stack = append(s.stack, map[string]string{}) }
func (s *scopes) pop()  { s.stack = s.stack[:len(s.stack)-1] }

func (s *scopes) declare(v *Node) {
	d := body.DName(v.Name)
	for s.visible(d) {
		d += "_"
	}
	s.stack[len(s.stack)-1][v.Local] = d
	s.names[v.Local] = d
}

// patternVars are the bindings `x instanceof T t` declares in an expression, in Java's evaluation order.
func patternVars(n *Node) []*Node {
	var out []*Node
	var visit func(n *Node)
	visit = func(n *Node) {
		if n == nil || n.K == "Refused" || n.K == "Lambda" || n.K == "SwitchExpr" || n.K == "LocalClass" {
			return
		}
		for _, c := range evalOrder(n) {
			visit(*c)
		}
		if n.K == "InstanceOf" && n.Var != nil {
			out = append(out, n.Var)
		}
	}
	visit(n)
	return out
}

// walk runs f over every expression of the member, children first, in the translator's statement order.
func (s *scopes) walk(f func(*Node, *scopes) *Node) {
	s.f, s.names, s.targets, s.monitors = f, map[string]string{}, map[*Node]bool{}, map[*Node]string{}
	m := s.cd.member
	s.push()
	switch m.K {
	case "Method":
		names := s.decls.ParamNames(s.cd.owner, m)
		for i, p := range m.Params {
			d := body.DName(p.Name)
			if i < len(names) && names[i] != "" {
				d = names[i]
			}
			s.stack[0][p.Local] = d
			s.names[p.Local] = d
		}
		if m.Body != nil {
			s.block(m.Body)
		}
	case "Init":
		if m.Body != nil {
			s.block(m.Body)
		}
	default:
		for _, root := range codeRoots(m) {
			*root = s.expr(*root)
		}
	}
	s.pop()
}

func (s *scopes) block(b *Node) {
	s.push()
	for i, st := range b.Stmts {
		b.Stmts[i] = s.stmt(st)
	}
	s.pop()
}

// nested is an if's, loop's or else's body: a block, or a statement in a scope of its own.
func (s *scopes) nested(n *Node) *Node {
	if n == nil {
		return nil
	}
	if n.K == "Block" {
		s.block(n)
		return n
	}
	s.push()
	n = s.stmt(n)
	s.pop()
	return n
}

func (s *scopes) expr(n *Node) *Node {
	if n == nil {
		return nil
	}
	Walk(n, "", func(_ string, c *Node) bool {
		switch c.K {
		case "Assign", "CompoundAssign":
			s.targets[c.Lhs] = true
		case "IncDec":
			s.targets[c.X] = true
		}
		return c.K != "Refused"
	})
	for _, v := range patternVars(n) {
		// B25: the translator declares a pattern's binding where it meets it, in the statement's scope; no
		// statement of its own names it
		s.declare(v)
		v.DName = s.names[v.Local]
	}
	return rewrite(n, func(c *Node) *Node {
		spec := Spec(c.K)
		if spec == nil || spec.Category != Expr {
			return c
		}
		if refusedChild(c) && !((c.K == "New" || c.K == "Call") && localClass(c.Sym)) {
			// calls refuses a local class's new and calls whole
			return c
		}
		out := s.f(c, s)
		if out != c && out.By == "" {
			out.By = CallsName
		}
		return out
	})
}

func (s *scopes) stmt(n *Node) *Node {
	switch n.K {
	case "Block":
		s.block(n)
	case "Var":
		n.Init = s.expr(n.Init)
		s.declare(n)
	case "ExprStmt", "Return", "Throw":
		n.X = s.expr(n.X)
	case "If":
		n.Cond = s.expr(n.Cond)
		n.Then = s.nested(n.Then)
		if n.Else != nil {
			if n.Else.K == "If" {
				n.Else = s.stmt(n.Else)
			} else {
				n.Else = s.nested(n.Else)
			}
		}
	case "While":
		n.Cond = s.expr(n.Cond)
		n.Body = s.nested(n.Body)
	case "DoWhile":
		n.Body = s.nested(n.Body)
		n.Cond = s.expr(n.Cond)
	case "For":
		s.push()
		for i, st := range n.Inits {
			n.Inits[i] = s.stmt(st)
		}
		n.Cond = s.expr(n.Cond)
		for i, st := range n.Update {
			n.Update[i] = s.stmt(st)
		}
		n.Body = s.nested(n.Body)
		s.pop()
	case "Synchronized":
		n.Lock = s.expr(n.Lock)
		s.push()
		if (n.Lock.K != "This" || n.Lock.Depth > 0) && s.monitorBound() {
			// B27 through the bindings evaluates the lock once into a local the block's locals can't shadow
			d := "monitor"
			for s.visible(d) {
				d += "_"
			}
			s.stack[len(s.stack)-1][" monitor"] = d
			s.monitors[n] = d
		}
		n.Body = s.nested(n.Body)
		s.pop()
	case "Try":
		n.Body = s.nested(n.Body)
		for _, c := range n.Catches {
			s.push()
			s.declare(c.Var)
			c.Body = s.nested(c.Body)
			s.pop()
		}
		n.Finally = s.nested(n.Finally)
	case "ForEach":
		n.X = s.expr(n.X)
		s.push()
		s.declare(n.Var)
		n.Body = s.nested(n.Body)
		s.pop()
	case "Switch":
		n.X = s.expr(n.X)
		for _, c := range n.Cases {
			for i, l := range c.Labels {
				if spec := Spec(l.K); spec != nil && spec.Category == Expr {
					c.Labels[i] = s.expr(l)
				}
			}
			s.push()
			for i, st := range c.Stmts {
				c.Stmts[i] = s.stmt(st)
			}
			s.pop()
		}
	case "Hoist":
		// desugar's temporary (B53): named like a translator temporary, a suffix when a visible name has it
		n.Init = s.expr(n.Init)
		d := n.DName
		for s.visible(d) {
			d += "_"
		}
		s.stack[len(s.stack)-1][n.Local] = d
		s.names[n.Local] = d
		n.DName = d
	case "Refused":
	default:
		// the forms control refuses: their expressions lower in place, so the first refusal is in source order
		for _, ch := range n.Children() {
			if spec := Spec(ch.Node.K); spec != nil && spec.Category == Expr {
				n.setChild(ch, s.expr(ch.Node))
			} else if spec != nil && spec.Category == Stmt {
				n.setChild(ch, s.nested(ch.Node))
			}
		}
	}
	return n
}

// monitorBound reports whether B27 enters the monitor through the engine bindings (asked once per member).
func (s *scopes) monitorBound() bool {
	if s.bound == 0 {
		s.bound = -1
		if enter, _, _ := monitorBound(s.cd.owner, s.decls); enter != nil {
			s.bound = 1
		}
	}
	return s.bound > 0
}

func sortStrings(s []string) { sort.Strings(s) }

// throwableUnlocked is R8's rule for a compiled throwable's synchronized members (cutover-2 Q11a): Java's monitor
// there only guards the lazily computed helpful NullPointerException message, which the compiled tree never computes
// (getExtendedNPEMessage is null), so a synchronized method or a synchronized (this) block of a throwable class lowers
// to its body alone, without the monitor engine: java-throwables needs no java-concurrent-sync, and the constructors
// that call such a member (NullPointerException's fillInStackTrace) keep their attributes.
func (c *control) throwableUnlocked() bool {
	return libMode(c.decls) && c.decls.Throwable(c.cd.owner)
}
