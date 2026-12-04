// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
)

// Instance initializers in constructors (JLS 12.5, compile-library CL57). Java runs a class's instance variable
// initializers and instance initializer blocks, in source order, in every constructor that doesn't start with
// this(...), right after its super(...) call. The whole-library compile declares a field with Java's zero default
// (its declaration pass keeps no initializer it can't copy as a literal), so the initializer must reach the
// constructors as statements, where the body passes lower it like any other assignment: FoldInstanceInitializers
// does that on stage J, before the declaration passes. A constructor whose initializer can't be lowered is a stub
// with that refusal, as one with a refused initializer block is.

// FoldInstanceInitializers moves a class's instance variable initializers and instance initializer blocks into its
// constructors, and reports how many it moved. An initializer that is the field's Java zero default (0, false, null)
// is dropped: the field starts with that value. javac's mandated default constructor that receives statements
// becomes an ordinary one (it is printed and lowered); a constructor that delegates to this(...) gets none.
func FoldInstanceInitializers(t *Node) int {
	if t.K != "Type" || t.JavaKind != "class" {
		return 0
	}
	var inits []*Node // the statements, in source order
	var kept []*Node
	for _, m := range t.Members {
		switch {
		case m.K == "Field" && m.Init != nil && !contains(m.Mods, "static"):
			if !zeroDefault(m.Init) {
				this := &Node{K: "This", T: typeSig(t), Implicit: true, By: FoldName}
				lhs := &Node{K: "GetField", Recv: this, Sym: m.Sym, T: m.Type, Implicit: true, By: FoldName,
					P: m.Init.P}
				inits = append(inits, &Node{K: "ExprStmt", X: &Node{K: "Assign", Lhs: lhs, Rhs: m.Init, T: m.Type,
					Implicit: true, By: FoldName, P: m.Init.P}, Implicit: true, By: FoldName, P: m.Init.P})
			}
			m.Init = nil
		case m.K == "Init" && !m.Static && m.Body != nil:
			inits = append(inits, m.Body)
			continue // the block leaves the members: its statements run in the constructors
		}
		kept = append(kept, m)
	}
	t.Members = kept
	if len(inits) == 0 {
		return 0
	}
	ctors := 0
	for _, m := range t.Members {
		if m.K != "Method" || m.Role != "ctor" {
			continue
		}
		ctors++
		if m.Body == nil {
			m.Body = &Node{K: "Block", Implicit: true, By: FoldName}
		}
		at := 0
		if len(m.Body.Stmts) > 0 && m.Body.Stmts[0].K == "CtorCall" {
			if m.Body.Stmts[0].Kind == "this" {
				continue
			}
			at = 1
		}
		stmts := make([]*Node, 0, len(m.Body.Stmts)+len(inits))
		stmts = append(stmts, m.Body.Stmts[:at]...)
		offset := maxLocal(m) + 1
		for _, s := range inits {
			stmts = append(stmts, renumberLocals(copyNode(s), offset))
		}
		m.Body.Stmts = append(stmts, m.Body.Stmts[at:]...)
		if m.Origin == "mandated" {
			m.Origin = ""
			m.Implicit = true
		}
	}
	if ctors == 0 {
		// no constructor in the corpus: javac's default one, with the initializers
		t.Members = append(t.Members, &Node{K: "Method", Role: "ctor", Name: "<init>",
			Sym: "M:" + t.Sym[len("T:"):] + ".<init>()V", Mods: []string{"public"}, Implicit: true, By: FoldName,
			Body: &Node{K: "Block", Stmts: inits, Implicit: true, By: FoldName}})
	}
	return len(inits)
}

// FoldName is the pass name FoldInstanceInitializers stamps on the nodes it makes.
const FoldName = "initfold"

// InitFoldPass is CL57 as a pass over a stage-J corpus, for the whole-library compile and its golden case (no emit
// pipeline lists it: the emit path's declaration pass keeps the initializers it copies).
var InitFoldPass = &Pass{Name: FoldName, Version: 1, Stage: StageJ, Needs: []string{"fir"}, Gives: []string{"initfold"},
	After: []string{LoadName}, Run: func(s *State) error {
		FoldCorpus(s.Corpus)
		return nil
	}}

// FoldCorpus runs FoldInstanceInitializers over every class of a corpus, member types included, and returns the
// symbols of the classes it changed.
func FoldCorpus(c *Corpus) []string {
	var folded []string
	var visit func(t *Node)
	visit = func(t *Node) {
		if FoldInstanceInitializers(t) > 0 {
			folded = append(folded, t.Sym)
		}
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	return folded
}

// zeroDefault reports whether an initializer is the field's Java zero default, a constant 0, false or null (through
// javac's conversions); -0.0 is not. A constant's text is FIR's (load.go constant).
func zeroDefault(n *Node) bool {
	for n != nil && (n.K == "Conv" || n.K == "Cast") && n.X != nil {
		n = n.X
	}
	if n == nil || n.K != "Lit" {
		return false
	}
	switch n.C {
	case "0", "false", "f:0", "d:0": // a float's and a double's positive zero bits
		return true
	}
	return n.T == "N"
}

// localIndex is a local symbol's number (L<n>), or -1 for any other symbol (a capture's K<n>).
func localIndex(sym string) int {
	if !strings.HasPrefix(sym, "L") {
		return -1
	}
	n, err := strconv.Atoi(sym[1:])
	if err != nil {
		return -1
	}
	return n
}

// maxLocal is the largest local number a method's parameters and body use (-1 when none).
func maxLocal(m *Node) int {
	max := -1
	note := func(sym string) {
		if n := localIndex(sym); n > max {
			max = n
		}
	}
	for _, p := range m.Params {
		note(p.Local)
	}
	Walk(m.Body, "", func(_ string, n *Node) bool {
		note(n.Local)
		for _, c := range n.Captures {
			note(c)
		}
		return true
	})
	return max
}

// renumberLocals adds offset to every local number in a copied initializer (its block's variables, its lambdas'
// parameters and captures): locals are numbered per method, and the initializer's own numbering would name the
// constructor's parameters.
func renumberLocals(n *Node, offset int) *Node {
	shift := func(sym string) string {
		if i := localIndex(sym); i >= 0 {
			return "L" + strconv.Itoa(i+offset)
		}
		return sym
	}
	Walk(n, "", func(_ string, x *Node) bool {
		x.Local = shift(x.Local)
		if len(x.Captures) > 0 {
			captures := make([]string, len(x.Captures)) // copyNode shares the list with the original
			for i, c := range x.Captures {
				captures[i] = shift(c)
			}
			x.Captures = captures
		}
		return true
	})
	return n
}

// RenumberLocals is renumberLocals for the whole-library compile's class initializer (CL75), which joins a class's
// static blocks into one method: each block's locals start past the previous ones.
func RenumberLocals(n *Node, offset int) *Node { return renumberLocals(n, offset) }

// MaxLocal is maxLocal for a statement or block (-1 when it names no local).
func MaxLocal(n *Node) int { return maxLocal(&Node{K: "Method", Body: n}) }
