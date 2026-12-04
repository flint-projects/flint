// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

func TestFoldInstanceInitializersRunsThemAfterSuper(t *testing.T) {
	// CL32: Java runs instance initializers in each constructor that calls super, after that call; a this(...)
	// constructor gets none; a zero default is dropped, -0.0 is not
	lit := func(c, sig string) *Node { return &Node{K: "Lit", C: c, T: sig} }
	superCall := &Node{K: "CtorCall", Kind: "super", Sym: "M:java.lang.Object.<init>()V"}
	ctor := &Node{K: "Method", Role: "ctor", Sym: "M:p.C.<init>(I)V", Params: []*Node{{K: "Param", Local: "L1"}},
		Body: &Node{K: "Block", Stmts: []*Node{superCall, {K: "Return"}}}}
	delegating := &Node{K: "Method", Role: "ctor", Sym: "M:p.C.<init>()V",
		Body: &Node{K: "Block", Stmts: []*Node{{K: "CtorCall", Kind: "this", Sym: "M:p.C.<init>(I)V"}}}}
	block := &Node{K: "Init", Body: &Node{K: "Block", Stmts: []*Node{{K: "Var", Local: "L1", Name: "k"}}}}
	c := &Node{K: "Type", JavaKind: "class", Sym: "T:p.C", Members: []*Node{
		{K: "Field", Sym: "F:p.C.a:I", Type: "I", Init: lit("-1", "I")},
		{K: "Field", Sym: "F:p.C.z:Z", Type: "Z", Init: lit("false", "Z")},
		{K: "Field", Sym: "F:p.C.n:D", Type: "D", Init: lit("d:-9223372036854775808", "D")},
		{K: "Field", Sym: "F:p.C.s:I", Type: "I", Mods: []string{"static"}, Init: lit("3", "I")},
		block, ctor, delegating}}
	if n := FoldInstanceInitializers(c); n != 3 {
		t.Fatalf("folded %d, want a, n and the block", n)
	}
	got := ctor.Body.Stmts
	if len(got) != 5 || got[0] != superCall || got[1].X.Lhs.Sym != "F:p.C.a:I" || got[2].X.Lhs.Sym != "F:p.C.n:D" ||
		got[3].K != "Block" || got[3].Stmts[0].Local != "L3" || got[4].K != "Return" {
		t.Fatalf("constructor statements: %+v", got)
	}
	if block.Body.Stmts[0].Local != "L1" {
		t.Fatal("the original block's local is renumbered in the copy only")
	}
	if len(delegating.Body.Stmts) != 1 {
		t.Fatal("a this(...) constructor runs no initializer")
	}
	for _, m := range c.Members {
		if m.K == "Init" || m.K == "Field" && m.Init != nil && m.Sym != "F:p.C.s:I" {
			t.Fatalf("left in the members: %+v", m)
		}
	}
}
