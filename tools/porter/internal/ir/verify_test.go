// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestVerifyNegative breaks each invariant on the loaded Sample corpus and expects the checker to name it.
func TestVerifyNegative(t *testing.T) {
	first := func(c *Corpus, kind string, match func(*Node) bool) *Node {
		var found *Node
		for _, u := range c.Units {
			Walk(u.Decls[0], "", func(_ string, n *Node) bool {
				if found == nil && n.K == kind && (match == nil || match(n)) {
					found = n
				}
				return found == nil
			})
		}
		if found == nil {
			t.Fatalf("no %s", kind)
		}
		return found
	}
	cases := []struct {
		inv, msg string
		breakIt  func(c *Corpus)
	}{
		{"schema", "unknown kind", func(c *Corpus) { first(c, "Lit", nil).K = "Literal" }},
		{"schema", "has no field label", func(c *Corpus) { first(c, "Lit", nil).Label = "x" }},
		{"schema", "Switch without kind", func(c *Corpus) { first(c, "Switch", nil).Kind = "" }},
		{"schema", "exactly one top-level Type", func(c *Corpus) { c.Units[0].Decls[0].Sym = "T:other" }},
		{"pos", "without a source position", func(c *Corpus) { first(c, "Return", nil).P = nil }},
		{"pos", "without a line", func(c *Corpus) { first(c, "Field", nil).Line = 0 }},
		{"I1", "Lit without t", func(c *Corpus) { first(c, "Lit", nil).T = "" }},
		{"I1", "Call without sym", func(c *Corpus) { first(c, "Call", nil).Sym = "" }},
		{"I1", "not a M: symbol", func(c *Corpus) { first(c, "Call", nil).Sym = "F:sample.Sample.count:I" }},
		{"I1", "is not an M: symbol", func(c *Corpus) { first(c, "Lambda", nil).Method = "apply" }},
		{"I3", "which nothing declares", func(c *Corpus) {
			first(c, "Call", nil).Sym = "M:sample.Sample.missing()V"
		}},
		{"I3", "names class java.util.Missing", func(c *Corpus) { first(c, "Local", nil).T = "Ljava/util/Missing;" }},
		{"I3", "is not declared in its method", func(c *Corpus) { first(c, "Local", nil).Local = "L99" }},
		{"I3", "is not a capture of its class", func(c *Corpus) {
			first(c, "Local", func(n *Node) bool { return n.Local == "K0" }).Local = "K1"
		}},
		{"I3", "is declared twice", func(c *Corpus) {
			m := first(c, "Method", func(n *Node) bool { return len(n.Params) == 2 })
			m.Params[1].Local = m.Params[0].Local
		}},
		{"I3", "which nothing declares", func(c *Corpus) { c.World.Symbols = c.World.Symbols[1:] }},
		{"I4", "DCall in stage J", func(c *Corpus) {
			n := first(c, "Call", nil)
			*n = Node{K: "DCall", T: n.T, Callee: "flint.f", P: n.P}
		}},
		{"I4", "Lambda in stage L", func(c *Corpus) { c.Header.Stage = StageL }},
		{"I4", "a string Conv in stage L", func(c *Corpus) {
			c.Header.Stage = StageL
			first(c, "Conv", func(n *Node) bool { return n.Kind == "string" })
		}},
		{"I6", "names the pass that made it", func(c *Corpus) { c.Units[0].Decls[0].By = "" }},
		{"I6", "which did not run", func(c *Corpus) { first(c, "Lit", nil).By = "operators" }},
		{"I9", "symbols are not sorted", func(c *Corpus) {
			s := c.World.Symbols
			s[0], s[1] = s[1], s[0]
		}},
		{"I9", "is declared twice", func(c *Corpus) {
			first(c, "Field", nil).Sym = first(c, "Field", func(n *Node) bool { return n.Name == "count" }).Sym
		}},
		{"I9", "units differ", func(c *Corpus) { c.Header.Units = c.Header.Units[:1] }},
		{"I9", "inferred type arguments are not sorted", func(c *Corpus) {
			first(c, "Call", func(n *Node) bool { return len(n.Inferred) > 0 }).Inferred = []string{"T=I", "A=I"}
		}},
	}
	for _, tc := range cases {
		c := loadCase(t, "sample")
		tc.breakIt(c)
		ps := Verify(c)
		found := false
		for _, p := range ps {
			if p.Inv == tc.inv && strings.Contains(p.Msg, tc.msg) {
				found = true
			}
		}
		if !found {
			t.Errorf("%s %q: not reported; got:\n%s", tc.inv, tc.msg, ps)
		}
	}
}

// TestPassManager: ordering, needs, stop-after, disable, dumps and the checker after each pass.
func TestPassManager(t *testing.T) {
	mark := func(name string) func(*State) error {
		return func(s *State) error {
			s.Corpus.Units[0].Decls[0].Facts = map[string]string{name: "ran"}
			return nil
		}
	}
	breaks := &Pass{Name: "breaks", Version: 1, Needs: []string{"fir"}, Run: func(s *State) error {
		s.Corpus.Units[0].Decls[0].P = nil
		return nil
	}}
	facts := &Pass{Name: "facts", Version: 1, Needs: []string{"fir"}, Gives: []string{"facts"}, Run: mark("facts")}
	types := &Pass{Name: "types", Version: 2, Needs: []string{"fir", "facts"}, After: []string{"facts"},
		Run: mark("types")}
	r, err := NewRegistry(LoadPass, facts, types, breaks)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := NewRegistry(LoadPass, LoadPass); err == nil {
		t.Fatal("a duplicate pass registered")
	}
	init := []string{"jtree"}
	for _, bad := range []struct {
		o    Options
		want string
	}{
		{Options{Passes: []string{"load", "nope"}, Initial: init}, "unknown pass nope"},
		{Options{Passes: []string{"load", "load"}, Initial: init}, "listed twice"},
		{Options{Passes: []string{"load", "types", "facts"}, Initial: init}, "must run after facts"},
		{Options{Passes: []string{"load", "types"}, Initial: init}, "needs facts"},
		{Options{Passes: []string{"facts"}, Initial: init}, "needs fir"},
		{Options{Passes: []string{"load", "facts", "types"}, Initial: init, Disable: []string{"facts"}}, "needs facts"},
		{Options{Passes: []string{"load"}, Initial: init, StopAfter: "facts"}, "not in the pipeline"},
		{Options{Passes: []string{"load"}, Initial: init, Dump: []string{DumpAll}}, "no output directory"},
	} {
		if _, err := r.Plan(bad.o); err == nil || !strings.Contains(err.Error(), bad.want) {
			t.Errorf("%+v: %v, want %q", bad.o, err, bad.want)
		}
	}
	inputs, err := ReadJTreeDir(filepath.Join(goldenRoot(t), "cases", "sample", "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	out := t.TempDir()
	st := &State{JTree: inputs}
	ran, err := r.Run(st, Options{Passes: []string{"load", "facts", "types", "breaks"}, Initial: init,
		StopAfter: "types", Dump: []string{"facts", "types"}, DumpDir: out, Verify: true})
	if err != nil || strings.Join(ran, " ") != "load facts types" {
		t.Fatalf("%v %v", ran, err)
	}
	entries, _ := os.ReadDir(out)
	var dumps []string
	for _, e := range entries {
		dumps = append(dumps, e.Name())
	}
	if strings.Join(dumps, " ") != "01-facts 02-types" {
		t.Fatalf("dumps %v", dumps)
	}
	c, err := ReadDir(filepath.Join(out, "02-types"))
	if err != nil {
		t.Fatal(err)
	}
	if len(c.Header.Passes) != 3 || c.Header.Passes[2] != (PassStamp{"types", 2}) || c.Units[0].Decls[0].Facts["types"] != "ran" {
		t.Fatalf("header %+v", c.Header)
	}
	// the checker stops a pass that breaks an invariant
	st = &State{JTree: inputs}
	if _, err := r.Run(st, Options{Passes: []string{"load", "breaks"}, Initial: init, Verify: true}); err == nil ||
		!strings.Contains(err.Error(), "pass breaks broke the IR invariants") {
		t.Fatalf("%v", err)
	}
	// a disabled pass is skipped
	st = &State{JTree: inputs}
	ran, err = r.Run(st, Options{Passes: []string{"load", "facts", "breaks"}, Initial: init, Disable: []string{"breaks"},
		Verify: true})
	if err != nil || strings.Join(ran, " ") != "load facts" {
		t.Fatalf("%v %v", ran, err)
	}
	// a failing pass names itself
	fails := &Pass{Name: "fails", Needs: []string{"fir"}, Run: func(*State) error { return errors.New("boom") }}
	r2, _ := NewRegistry(LoadPass, fails)
	if _, err := r2.Run(&State{JTree: inputs}, Options{Passes: []string{"load", "fails"}, Initial: init}); err == nil ||
		err.Error() != "pass fails: boom" {
		t.Fatalf("%v", err)
	}
}

// TestCLI runs the ir subcommand over the sample case.
func TestCLI(t *testing.T) {
	var out, errOut strings.Builder
	dir := t.TempDir()
	jt := filepath.Join(goldenRoot(t), "cases", "sample", "jtree")
	if s := Main([]string{"--jtree", jt, "--verify-ir", "--dump-ir", "all", "--output", dir}, "", &out, &errOut); s != 0 {
		t.Fatalf("%d %s", s, errOut.String())
	}
	if !strings.Contains(out.String(), "2 units") {
		t.Fatalf("%s", out.String())
	}
	if diffs, err := compareTrees(filepath.Join(goldenRoot(t), "cases", "sample", "ir"), dir); err != nil || len(diffs) > 0 {
		t.Fatalf("%v %v", err, diffs)
	}
	out.Reset()
	if s := Main([]string{"--golden", goldenRoot(t)}, "", &out, &errOut); s != 0 {
		t.Fatalf("%d %s %s", s, out.String(), errOut.String())
	}
	if s := Main([]string{"--jtree", jt, "--stop-after", "types"}, "", &out, &errOut); s != 1 {
		t.Fatalf("stop after an unknown pass: status %d", s)
	}
	if s := Main([]string{"--bogus"}, "", &out, &errOut); s != 2 {
		t.Fatalf("an unknown flag: status %d", s)
	}
}

// TestVerifyModuleFunctions: stage L may follow a unit's Type with module-level Methods (R28's forwarders, B8);
// stage J may not, and nothing else may follow the Type.
func TestVerifyModuleFunctions(t *testing.T) {
	build := func(stage string, extra *Node) *Corpus {
		c := NewCorpus()
		c.Header.Stage, c.Header.Passes = stage, []PassStamp{{Name: "fixture", Version: 1}}
		c.Header.Units = []string{"p.A"}
		ty := &Node{K: "Type", Sym: "T:p.A", JavaKind: "class", Nesting: "top", By: "fixture", Implicit: true}
		c.Units = []*Unit{{Schema: Schema, Name: "p.A", Source: "p/A.java", Decls: []*Node{ty, extra}}}
		return c
	}
	fn := func() *Node {
		return &Node{K: "Method", Sym: "M:p.A.f()V", Role: "method", By: "fixture", Implicit: true}
	}
	if ps := Verify(build(StageL, fn())); len(ps) > 0 {
		t.Fatalf("a module-level Method in stage L:\n%s", ps)
	}
	if ps := Verify(build(StageJ, fn())); !ps.Has("schema") {
		t.Fatal("a module-level Method in stage J passes")
	}
	field := &Node{K: "Field", Sym: "F:p.A.x:I", Type: "I", By: "fixture", Implicit: true}
	if ps := Verify(build(StageL, field)); !ps.Has("schema") {
		t.Fatal("a module-level Field in stage L passes")
	}
}
