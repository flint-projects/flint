// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
)

// DesugarName is the desugar pass's name.
const DesugarName = "desugar"

// DesugarPass is L7 (compiler-ir.md 2.1, 1.11), the first body pass: it rewrites Java forms D has no counterpart
// for into forms the later passes lower, before any of them looks at the expressions inside.
//   - B16: `assert` goes (Java's assertions are off unless the JVM runs with -ea), with its condition and message,
//     which are never evaluated; an Empty statement keeps the rule.
//   - B39: a multi-catch `catch (A | B e) { ... }` is one catch clause per alternative, each with its own copy of the
//     block (Java's alternatives are disjoint classes, so their order doesn't matter).
//   - B41: a switch statement's arrow cases `case X -> s;` are case groups that end in a break unless s always jumps
//     (an arrow case never falls through); an expression is a statement, a block keeps its braces.
var DesugarPass = &Pass{Name: DesugarName, Version: 1, Stage: StageJL, Needs: []string{"fir", "world"},
	Gives: []string{"desugar"}, After: []string{WorldName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { desugarCode(cd, decls) })
		return nil
	}}

func desugarCode(cd code, decls Decls) {
	desugarWith(cd, decls, new(int), nil)
}

// desugarWith desugars one member, counting B50's classes in classes (shared with the lambdas inside it); enclosing
// are the members a lambda's synthetic method is nested in, innermost first.
func desugarWith(cd code, decls Decls, classes *int, enclosing []*Node) {
	m := cd.member
	if (m.K != "Method" && m.K != "Init") || m.Body == nil {
		return
	}
	d := &desugar{cd: cd, decls: decls, classes: classes, enclosing: enclosing}
	m.Body = d.stmt(m.Body)
}

type desugar struct {
	cd    code
	decls Decls
	next  int // the next free local symbol, once one is needed
	// labels counts the labels B51 gave statement switches (switch1, switch2, ...)
	labels int
	// classes counts B50's classes in the member, nested lambdas' included (Lambda1, Lambda2, ...)
	classes *int
	// enclosing are the members a lambda's synthetic method is nested in (B50), innermost first
	enclosing []*Node
	// locals are B49's local classes by binary name: their D class and the capture arguments a creation passes
	locals map[string]*localMade
}

// localMade is a local class B49 lowered: its D declaration and the capture arguments its creations pass.
type localMade struct {
	decl *Node
	args []*Node
}

func (d *desugar) local() string {
	if d.next == 0 {
		d.next = nextLocal(d.cd.member)
	}
	if f := floorOf(d.cd.member); d.next < f {
		d.next = f
	}
	d.next++
	return "L" + strconv.Itoa(d.next-1)
}

// multiCatch is B39: each alternative of a multi-catch gets its own catch clause, with a copy of the block in which
// the caught variable is a local of its own.
func (d *desugar) multiCatch(n *Node) {
	var out []*Node
	for _, c := range n.Catches {
		if len(c.Types) < 2 {
			out = append(out, c)
			continue
		}
		for i, t := range c.Types {
			cc := c
			if i > 0 {
				cc = copyNode(c)
				d.renameLocals(cc)
			}
			cc.Types = []string{t}
			cc.Var.Type = t
			tag(cc, "B39")
			out = append(out, cc)
		}
	}
	n.Catches = out
}

// renameLocals gives every variable a copied clause declares (the caught one and its block's locals) a new local
// symbol, and every use of it.
func (d *desugar) renameLocals(n *Node) {
	fresh := map[string]string{}
	Walk(n, "", func(_ string, x *Node) bool {
		if (x.K == "Var" || x.K == "Param") && x.Local != "" && fresh[x.Local] == "" {
			fresh[x.Local] = d.local()
		}
		return x.K != "Type" // a local class's locals are its own (captures are K<n>)
	})
	Walk(n, "", func(_ string, x *Node) bool {
		if to, ok := fresh[x.Local]; ok {
			x.Local = to
		}
		return x.K != "Type"
	})
}

// arrows is B41: a switch statement's arrow cases become case groups that never fall through.
func (d *desugar) arrows(n *Node) {
	if n.K != "Switch" {
		return
	}
	for _, c := range n.Cases {
		if !c.Arrow || c.Guard != nil {
			continue
		}
		body := c.Body
		if body == nil {
			continue
		}
		if spec := Spec(body.K); spec != nil && spec.Category == Expr {
			body = &Node{K: "ExprStmt", X: body, P: body.P, Implicit: true, By: DesugarName}
		}
		c.Stmts, c.Body, c.Arrow = []*Node{body}, nil, false
		if body.K == "Block" && body.By == DesugarName {
			c.Stmts = body.Stmts // B51's `selected = e; break;` for a yield: the case's own statements
		}
		if !jumps(body) {
			c.Stmts = append(c.Stmts, &Node{K: "Break", Implicit: true, By: DesugarName})
		}
		tag(c, "B41")
	}
}

// stmt rewrites a statement and the statements nested in it (not those of a local class or a lambda).
func (d *desugar) stmt(n *Node) *Node {
	if n == nil || n.K == "Refused" {
		return n
	}
	switch n.K {
	case "Assert":
		e := &Node{K: "Empty", P: n.P, Line: n.Line, Implicit: n.Implicit, By: DesugarName}
		tag(e, "B16")
		return e
	case "LocalClass":
		return n
	case "Try":
		if len(n.Resources) > 0 {
			n = d.resources(n) // B54
			if n.K != "Try" {
				return d.stmt(n)
			}
		}
		d.multiCatch(n)
	case "Switch":
		if n.Kind == "pattern" {
			if out := d.patterns(n); out != nil {
				return d.stmt(out) // B52
			}
		}
		d.arrows(n)
	case "ExprStmt":
		d.boxedUpdate(n) // B56
	case "ForEach":
		if out := d.iterable(n, nil); out != nil {
			n = out
		}
	case "Labeled":
		if n.Body != nil && n.Body.K == "ForEach" {
			if out := d.iterable(n.Body, n); out != nil {
				n = out
			}
		}
	}
	if n.K == "Block" {
		n.Stmts = d.list(n.Stmts)
		return n
	}
	if n.K == "Case" {
		n.Stmts = d.list(n.Stmts)
		if n.Body != nil {
			if s := Spec(n.Body.K); s != nil && s.Category == Stmt {
				n.Body = d.nested(n.Body)
			}
		}
		return n
	}
	for _, ch := range n.Children() {
		if s := Spec(ch.Node.K); s != nil && (s.Category == Stmt || ch.Node.K == "Case" || ch.Node.K == "Catch") {
			n.setChild(ch, d.nested(ch.Node))
		}
	}
	return n
}

// list desugars a block's statements: what B51 places before a statement goes into the list, in order.
func (d *desugar) list(stmts []*Node) []*Node {
	var out []*Node
	for _, s := range stmts {
		if s != nil && s.K == "LocalClass" && s.By != DesugarName && s.Decl != nil {
			out = append(out, d.localStatement(s))
			continue
		}
		for _, x := range append(d.switchValues(s), s) {
			out = append(out, d.functionals(x)...) // B50's classes, declared before the statement
			out = append(out, d.stmt(x))
		}
	}
	return out
}

// nested desugars a statement that stands alone (an if's or loop's body): what B51 places before it makes a block.
func (d *desugar) nested(s *Node) *Node {
	if s == nil || s.K == "Block" || s.K == "Case" || s.K == "Catch" {
		return d.stmt(s)
	}
	pre := d.switchValues(s)
	pre = append(pre, d.functionals(s)...)
	if len(pre) == 0 {
		return d.stmt(s)
	}
	return d.stmt(d.block(append(pre, s)...))
}

// localStatement is B49 for a local class declaration: its static class in place, or the statement refused.
func (d *desugar) localStatement(s *Node) *Node {
	decl, args, r := d.localClass(s.Decl)
	if r != nil {
		// the declaration stays (its members are still named), and control refuses it with this reason
		if s.Facts == nil {
			s.Facts = map[string]string{}
		}
		s.Facts[DesugarName] = r.Detail
		s.Facts[DesugarName+".form"], s.Facts[DesugarName+".slice"], s.Facts[DesugarName+".rule"] = r.Form, r.Slice, r.Rule
		return s
	}
	if d.locals == nil {
		d.locals = map[string]*localMade{}
	}
	d.locals[strings.TrimPrefix(s.Decl.Sym, "T:")] = &localMade{decl: decl, args: args}
	out := &Node{K: "LocalClass", Decl: decl, Line: s.Line, P: s.P, Implicit: s.Implicit, By: DesugarName}
	tag(out, "B49")
	return out
}
