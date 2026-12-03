// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// settleUnit is a one-type stage-L unit in module flint.p.<lower-case name>.
func settleUnit(name string, members []*ir.Node, bases ...string) *ir.Unit {
	t := &ir.Node{K: "Type", Sym: "T:p." + name, JavaKind: "class", Nesting: "top", By: "fixture", Implicit: true,
		Element: "p." + name, DName: name, DKind: "class", Bases: bases, Members: members}
	for _, b := range bases {
		t.Imports = append(t.Imports, b+"=flint.p."+strings.ToLower(b)+"."+b)
	}
	return &ir.Unit{Schema: ir.Schema, Name: "p." + name, Source: "p/" + name + ".java", Package: "p",
		Decls: []*ir.Node{t}, DModule: "flint.p." + strings.ToLower(name), Upstream: "openjdk@21.0.13", Leaf: true}
}

func ctorNode(owner string, params ...string) *ir.Node {
	m := &ir.Node{K: "Method", Sym: "M:p." + owner + ".<init>()V", Role: "ctor", Element: "p." + owner + "#<init>()"}
	for i, prm := range params {
		typ, name, _ := strings.Cut(prm, " ")
		m.Params = append(m.Params, &ir.Node{K: "Param", Local: "L" + string(rune('1'+i)), Name: name, Type: "?",
			DType: typ})
	}
	return m
}

// TestSettleReadsGeneratedFacts: a subclass whose base the batch generates learns the base's constructors from the
// base's stage-L declarations in the next round, with no describe, and the batch settles once a round repeats.
func TestSettleReadsGeneratedFacts(t *testing.T) {
	lowered := map[string]int{}
	lower := func(id string, f Facts) (*ir.Unit, error) {
		lowered[id]++
		switch id {
		case "p.Base":
			return settleUnit("Base", []*ir.Node{ctorNode("Base", "string name", "size_t line")}), nil
		case "p.Sub":
			if f.Overloads == nil {
				return nil, Unsupportedf("a Throwable subclass whose D base constructors are unknown")
			}
			var members []*ir.Node
			for _, params := range f.Overloads {
				members = append(members, ctorNode("Sub", params...))
			}
			return settleUnit("Sub", members, "Base"), nil
		}
		t.Fatalf("lowered %s", id)
		return nil, nil
	}
	facts := func(id string, generated *IRFacts) Facts {
		if id != "p.Sub" {
			return Facts{}
		}
		return AssembleFacts("flint.p.base.Base", nil, generated.Facts)
	}
	r, err := Settle([]string{"p.Base", "p.Sub"}, lower, facts, nil, 16)
	if err != nil {
		t.Fatal(err)
	}
	if r.Rounds != 3 || !reflect.DeepEqual(r.SettledTypes(), []string{"p.Base", "p.Sub"}) || len(r.Rejected) != 0 {
		t.Fatalf("rounds %d, settled %v, rejected %v", r.Rounds, r.SettledTypes(), r.Rejected)
	}
	got := r.Units["p.Sub"].Decls[0].Members[0].Params
	if len(got) != 2 || got[1].DType != "ulong" { // the base's facts, as a description spells them
		t.Fatalf("Sub's constructor %+v", got)
	}
	if lowered["p.Sub"] != 3 {
		t.Fatalf("lowered Sub %d times", lowered["p.Sub"])
	}
}

// TestSettleCycle: two types that each generate only while the other doesn't trade places until the generated set
// repeats; then the batch restarts from the union and only shrinks (Porter.Emit's rule), so settle ends.
func TestSettleCycle(t *testing.T) {
	var batch map[string]bool
	var prev map[string]bool
	cur := map[string]bool{}
	lower := func(id string, _ Facts) (*ir.Unit, error) {
		other := map[string]string{"p.A": "p.B", "p.B": "p.A"}[id]
		if prev[other] || (batch != nil && !batch[id]) {
			return nil, Unsupportedf("needs %s's row", other)
		}
		cur[id] = true
		return settleUnit(strings.TrimPrefix(id, "p."), nil), nil
	}
	onBatch := func(b map[string]bool) { batch, prev, cur = b, cur, map[string]bool{} }
	r, err := Settle([]string{"p.A", "p.B"}, lower, func(string, *IRFacts) Facts { return Facts{} }, onBatch, 16)
	if err != nil {
		t.Fatal(err)
	}
	if r.Rounds >= 16 || len(r.Units) != 0 || len(r.Rejected) != 2 {
		t.Fatalf("rounds %d, units %v, rejected %v", r.Rounds, r.SettledTypes(), r.Rejected)
	}
}

// TestSettleStopsAtMaxRounds: a lowering that never repeats stops at the round limit.
func TestSettleStopsAtMaxRounds(t *testing.T) {
	n := 0
	lower := func(id string, _ Facts) (*ir.Unit, error) {
		n++
		return settleUnit("A", []*ir.Node{{K: "Alias", Name: "a", Target: strings.Repeat("b", n)}}), nil
	}
	r, err := Settle([]string{"p.A"}, lower, func(string, *IRFacts) Facts { return Facts{} }, nil, 4)
	if err != nil || r.Rounds != 4 {
		t.Fatalf("rounds %d, %v", r.Rounds, err)
	}
	if _, err := Settle([]string{"p.A"}, func(string, Facts) (*ir.Unit, error) { return nil, os.ErrInvalid },
		func(string, *IRFacts) Facts { return Facts{} }, nil, 4); err != os.ErrInvalid {
		t.Fatalf("a lowering failure that isn't Unsupported ends settle: %v", err)
	}
}

// TestIRFactsMatchDescribe compiles the printer golden's base and interface modules and describes them with the D
// compiler (gate/porter_describe.d): the facts read off the IR are what the description says (principle 5).
func TestIRFactsMatchDescribe(t *testing.T) {
	root, _ := filepath.Abs("../../../..")
	dmd := filepath.Join(root, ".tools", "dmd2", "linux", "bin64")
	if _, err := os.Stat(filepath.Join(dmd, "dmd")); err != nil {
		t.Skip("no pinned dmd in .tools")
	}
	t.Setenv("PATH", dmd+string(os.PathListSeparator)+os.Getenv("PATH"))
	dir := filepath.Join(printGoldenRoot, "decls")
	c, err := ir.ReadDir(filepath.Join(dir, "fir"))
	if err != nil {
		t.Fatal(err)
	}
	facts := NewIRFacts(c.Units)
	symbols := []string{"flint.p.base.Base", "flint.p.shape.Shape"}
	src := t.TempDir() // the printed modules, under their D names
	for _, m := range []string{"flint/p/base", "flint/p/shape"} {
		data, err := os.ReadFile(filepath.Join(dir, "d", m+".d.expected"))
		if err != nil {
			t.Fatal(err)
		}
		os.MkdirAll(filepath.Join(src, filepath.Dir(m)), 0o755)
		if err := os.WriteFile(filepath.Join(src, m+".d"), data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	described, err := NewDescriber(NewRepo(root), t.TempDir()).Describe("dmd", "", "", []string{src}, symbols)
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range symbols {
		want := DFactsFromDescription(s, described[s])
		if s == "flint.p.base.Base" {
			// describe!(T) reads constructors through getOverloads(T, "__ctor") from its probe module, which drops the
			// protected one a subclass's super(...) may call; the IR keeps it (compiler-ir.md 1.6, B8 findings)
			want.Ctors = append([][]string{{"string name"}}, want.Ctors...)
		}
		got, ok := facts.Facts(s)
		if !ok || !reflect.DeepEqual(got, want) {
			t.Errorf("%s: IR facts\n%+v\ndescription\n%+v\n%s", s, got, want, described[s])
		}
	}
}
