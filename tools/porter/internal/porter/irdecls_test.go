// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// TestDeclarationsGolden: each declaration-pass golden case (testdata/ir/cases/decl-*, B3) prints, from its last
// dump, every element's D declaration as Derive writes it, its row and its pending reason, and the refused types
// (decls.expected). FLINT_IR_UPDATE=1 rewrites them for review.
func TestDeclarationsGolden(t *testing.T) {
	cases, err := filepath.Glob("../../testdata/ir/cases/decl-*")
	if err != nil || len(cases) < 15 {
		t.Fatalf("want three golden cases per declaration pass, found %d: %v", len(cases), err)
	}
	perPass := map[string]int{}
	for _, dir := range cases {
		name := filepath.Base(dir)
		perPass[strings.Split(name, "-")[1]]++
		got, err := declarationsOf(dir)
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		want := filepath.Join(dir, "decls.expected")
		if os.Getenv("FLINT_IR_UPDATE") != "" {
			if err := os.WriteFile(want, []byte(got), 0o644); err != nil {
				t.Fatal(err)
			}
			continue
		}
		expected, _ := os.ReadFile(want)
		if got != string(expected) {
			t.Errorf("%s differs (FLINT_IR_UPDATE=1 rewrites it):\n%s", want, got)
		}
	}
	for _, pass := range []string{"select", "place", "types", "members", "constants"} {
		if perPass[pass] < 3 {
			t.Errorf("pass %s has %d golden cases, want 3 (positive, refusal, hazard)", pass, perPass[pass])
		}
	}
}

// declarationsOf runs a case's passes and prints its declarations.
func declarationsOf(dir string) (string, error) {
	trees, err := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		return "", err
	}
	in, err := ir.ReadInputs(filepath.Join(dir, "inputs.json"))
	if err != nil {
		return "", err
	}
	st := &ir.State{JTree: trees, API: filepath.Join(dir, "api"), Inputs: in}
	if _, err := ir.Default().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName, ir.SelectName,
		ir.PlaceName, ir.TypesName, ir.MembersName, ir.ConstantsName}, Initial: []string{"jtree"},
		Verify: true}); err != nil {
		return "", err
	}
	decls := IRDeclarations(st, "../../../..")
	var b strings.Builder
	var refused []string
	for id := range st.Declared.Refused {
		refused = append(refused, id)
	}
	sort.Strings(refused)
	for _, id := range refused {
		b.WriteString("refused " + id + ": " + st.Declared.Refused[id] + "\n")
	}
	for _, u := range st.Corpus.Units {
		if u.DModule != "" {
			leaf := ""
			if u.Leaf {
				leaf = " (leaf)"
			}
			b.WriteString("module " + u.Name + ": " + u.DModule + leaf + "\n")
		}
	}
	var elements []string
	for el := range decls {
		elements = append(elements, el)
	}
	sort.Strings(elements)
	for _, el := range elements {
		d := decls[el]
		switch {
		case d.pending != "":
			b.WriteString("pending " + el + ": " + d.pending + "\n")
			continue
		case d.row != "":
			b.WriteString("row " + el + ": " + strings.TrimSpace(d.row) + "\n")
		default:
			b.WriteString("decl " + el + "\n")
		}
		if d.head != "" {
			for _, line := range strings.Split(d.head, "\n") {
				b.WriteString("    " + line + "\n")
			}
		}
		if d.atomic != "" {
			b.WriteString("    (decision 4: " + d.atomic + ")\n")
		}
	}
	for _, u := range st.Corpus.Units {
		for _, t := range u.Decls {
			ir.Walk(t, "", func(_ string, n *ir.Node) bool {
				switch n.K {
				case "Alias":
					b.WriteString("alias " + n.Name + " = " + n.Target + "\n")
				case "HandBlock":
					b.WriteString("hand " + n.Type + ": " + strings.Join(n.Names, ", ") + "\n")
				case "Field":
					if n.Storage == ir.StorageHandle { // R29: no declaration and no row; B47 takes the calls on it
						b.WriteString("handle " + n.Element + ": " + ir.HandleOf(n) + "\n")
					}
				case "Type":
					if len(n.Mixins) > 0 {
						b.WriteString("mixins " + n.Element + ": " + strings.Join(n.Mixins, ", ") + "\n")
					}
				}
				return n.K == "Type"
			})
		}
	}
	return b.String(), nil
}

// TestRuleGoldensExist: every golden case api/compiler/rules.json names for a rule is a case under
// testdata/ir/cases (compiler-ir.md 5.4: "rules.json names them, and a test checks the names resolve").
func TestRuleGoldensExist(t *testing.T) {
	named := 0
	for _, r := range tables.T().Rules.Rules {
		for _, g := range r.Goldens {
			named++
			if _, err := os.Stat(filepath.Join("../../testdata/ir/cases", g, "case.json")); err != nil {
				t.Errorf("rules.json: %s names golden case %s, which doesn't exist", r.ID, g)
			}
		}
	}
	if named == 0 {
		t.Error("rules.json names no golden case")
	}
}
