// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"path/filepath"
	"testing"
)

// lowerCase runs the lower golden case's pipeline up to a pass.
func lowerCase(t *testing.T, stop string) *Corpus {
	t.Helper()
	dir := filepath.Join(goldenRoot(t), "cases", "lower")
	inputs, err := ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	decls, err := ReadDecls(filepath.Join(dir, "decls.json"))
	if err != nil {
		t.Fatal(err)
	}
	st := &State{JTree: inputs, API: filepath.Join(dir, "api"), Decls: decls}
	if _, err := Default().Run(st, Options{Passes: []string{LoadName, WorldName, ConvertName, OperatorsName,
		CallsName, ControlName, PendingName, AttrsName}, Initial: []string{"jtree"}, StopAfter: stop,
		Verify: true}); err != nil {
		t.Fatal(err)
	}
	return st.Corpus
}

// TestLowerStages: the body passes leave the transitional stage JL, pending leaves stage L, and the checker holds
// stage L to I4 and I7 where JL admits both stages' forms.
func TestLowerStages(t *testing.T) {
	if c := lowerCase(t, OperatorsName); c.Header.Stage != StageJL {
		t.Fatalf("after operators: stage %s", c.Header.Stage)
	}
	c := lowerCase(t, AttrsName)
	if c.Header.Stage != StageL {
		t.Fatalf("after attrs: stage %s", c.Header.Stage)
	}
	// a J-only form in a lowered body breaks I4 in stage L, and a refusal inside a body breaks I7
	var body *Node
	for _, m := range c.Unit("b4.Ops").Decls[0].Members {
		if m.K == "Method" && m.Name == "loops" {
			body = m.Body
		}
	}
	if body == nil {
		t.Fatal("no loops body")
	}
	saved := body.Stmts[0]
	body.Stmts[0] = &Node{K: "ExprStmt", P: saved.P, X: &Node{K: "Concat", T: sigString, P: saved.P,
		Args: []*Node{{K: "Lit", T: sigString, C: "s:61", P: saved.P}}}}
	if ps := Verify(c); !ps.Has("I4") {
		t.Errorf("a Concat in stage L: %s", ps)
	}
	c.Header.Stage = StageJL
	if ps := Verify(c); ps.Has("I4") {
		t.Errorf("a Concat in stage JL: %s", ps)
	}
	c.Header.Stage = StageL
	body.Stmts[0] = &Node{K: "Refused", Form: "x", P: saved.P}
	if ps := Verify(c); !ps.Has("I7") {
		t.Errorf("a refusal in a stage-L body: %s", ps)
	}
}

// TestFirstRefusal: the first refusal of a member is the first in source order, whichever pass made it.
func TestFirstRefusal(t *testing.T) {
	m := &Node{K: "Method", P: []int{0, 100}, Body: &Node{K: "Block", P: []int{0, 100}, Stmts: []*Node{
		{K: "Return", P: []int{10, 50}, X: &Node{K: "Binary", P: []int{17, 49},
			L: &Node{K: "Refused", Form: "later", P: []int{30, 40}},
			R: &Node{K: "Refused", Form: "earlier", P: []int{20, 25}}}},
	}}}
	if r := FirstRefusal(m); r == nil || r.Form != "earlier" {
		t.Fatalf("first refusal %+v", r)
	}
	m.Body.Stmts[0].X.L.K, m.Body.Stmts[0].X.R.K = "Lit", "Concat"
	m.Body.Stmts[0].X.L.T, m.Body.Stmts[0].X.R.T = "I", sigString
	if r := FirstRefusal(m); r == nil || r.Form != "unlowered Concat" {
		t.Fatalf("an unlowered J-only form: %+v", r)
	}
}

// TestLowerMemberIsACopy: lowering a deep copy leaves the original untouched (the porter's comparison lowers each
// body once per derivation round from the same tree).
func TestLowerMemberIsACopy(t *testing.T) {
	c := lowerCase(t, WorldName)
	owner := c.Unit("b4.Ops").Decls[0]
	for _, m := range owner.Members {
		if m.K != "Method" || m.Name != "names" {
			continue
		}
		before, _ := Marshal(m)
		for i := 0; i < 2; i++ {
			copied := CopyNode(m)
			if first := LowerMember(owner, copied, NoDecls{}); first == nil {
				t.Fatal("no refusal without declaration facts")
			}
		}
		after, _ := Marshal(m)
		if string(before) != string(after) {
			t.Fatal("lowering a copy changed the original")
		}
		return
	}
	t.Fatal("no names method")
}
