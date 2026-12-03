// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "strconv"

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
	m := cd.member
	if (m.K != "Method" && m.K != "Init") || m.Body == nil {
		return
	}
	d := &desugar{cd: cd, decls: decls}
	m.Body = d.stmt(m.Body)
}

type desugar struct {
	cd    code
	decls Decls
	next  int // the next free local symbol, once one is needed
}

func (d *desugar) local() string {
	if d.next == 0 {
		d.next = nextLocal(d.cd.member)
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
		d.multiCatch(n)
	case "Switch":
		d.arrows(n)
	}
	for _, ch := range n.Children() {
		if s := Spec(ch.Node.K); s != nil && (s.Category == Stmt || ch.Node.K == "Case" || ch.Node.K == "Catch") {
			n.setChild(ch, d.stmt(ch.Node))
		}
	}
	return n
}
