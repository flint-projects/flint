// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// TestIRSamplingOnTheRound4Goldens loads the javac trees of the types with committed goldens (round 4,
// api/port-oracle/openjdk-21.0.13) and samples each golden body from its FIR types: the element, its parameter types
// and its receiver constructor's, and its constants. It needs Phase A's jtree corpus: FLINT_JTREE names its
// openjdk-21.0.13 directory (tools/porter/jtree_corpus.py --cached .flint/cache/jtree builds it).
func TestIRSamplingOnTheRound4Goldens(t *testing.T) {
	dir := os.Getenv("FLINT_JTREE")
	if dir == "" {
		t.Skip("FLINT_JTREE names no jtree corpus")
	}
	goldenDir := "../../../../api/port-oracle/openjdk-21.0.13"
	entries, err := os.ReadDir(goldenDir)
	if err != nil {
		t.Fatal(err)
	}
	goldens := map[string]*body.Golden{}
	wanted := map[string]bool{} // top-level type -> its jtree file is needed
	for _, e := range entries {
		var g body.GoldenFile
		data, err := os.ReadFile(filepath.Join(goldenDir, e.Name()))
		if err != nil || json.Unmarshal(data, &g) != nil {
			t.Fatal(e.Name(), err)
		}
		for el, b := range g.Bodies {
			goldens[el] = b
		}
		wanted[strings.ReplaceAll(g.Type, ".", "/")+".java.jtree.json"] = true
	}
	var inputs []ir.JTreeInput
	err = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		for w := range wanted {
			if strings.HasSuffix(path, "/"+w) {
				data, err := os.ReadFile(path)
				if err != nil {
					return err
				}
				rel, _ := filepath.Rel(dir, path)
				in, err := ir.NewJTreeInput(filepath.ToSlash(rel), data)
				if err != nil {
					return err
				}
				inputs = append(inputs, in)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	c, err := ir.Load(inputs)
	if err != nil {
		t.Fatal(err)
	}
	// an element id spells a parameter type as the source writes it: compare simple names
	norm := func(el string) string {
		head, params, ok := strings.Cut(el, "(")
		if !ok {
			return el
		}
		parts := strings.Split(strings.TrimSuffix(params, ")"), ",")
		for i, p := range parts {
			parts[i] = p[strings.LastIndexByte(p, '.')+1:]
		}
		return head + "(" + strings.Join(parts, ",") + ")"
	}
	byElement := map[string]*IRBody{}
	for _, b := range IRBodies(c) {
		byElement[norm(b.Element)] = b
	}
	var found, typed, same, subset, differ int
	var missing, mistyped, differing []string
	for el, g := range goldens {
		b := byElement[norm(el)]
		if b == nil {
			missing = append(missing, el)
			continue
		}
		found++
		var maker []body.JType
		if g.Ctor != "" {
			m := byElement[norm(g.Ctor)]
			if m == nil {
				missing = append(missing, g.Ctor+" (receiver constructor)")
				continue
			}
			maker = m.Params
		}
		arity := len(maker) + len(b.Params)
		ok := true
		for _, cs := range g.Cases {
			ok = ok && len(cs.Ctor)+len(cs.Args) == arity
		}
		if !ok {
			mistyped = append(mistyped, el)
			continue
		}
		typed++
		sampled := map[string]bool{}
		for _, in := range IRInputs(b, maker, nil) {
			sampled[strings.Join(in, ",")] = true
		}
		recorded := map[string]bool{}
		for _, cs := range g.Cases {
			recorded[strings.Join(append(append([]body.Value{}, cs.Ctor...), cs.Args...), ",")] = true
		}
		inside := true
		for k := range recorded {
			inside = inside && sampled[k]
		}
		switch {
		case inside && len(recorded) == len(sampled):
			same++
		case inside:
			subset++
		default:
			differ++
			var only []string
			for k := range recorded {
				if !sampled[k] {
					only = append(only, "("+k+")")
				}
			}
			sort.Strings(only)
			if len(only) > 3 {
				only = only[:3]
			}
			differing = append(differing, el+": recorded, not sampled: "+strings.Join(only, " "))
		}
	}
	sort.Strings(missing)
	sort.Strings(differing)
	t.Logf("%d golden bodies: %d found in the FIR, %d with the golden's arity; inputs sampled from FIR types: %d the "+
		"same, %d a superset (Temurin skipped cases), %d different", len(goldens), found, typed, same, subset, differ)
	for _, el := range differing {
		t.Logf("  different: %s", el)
	}
	if len(missing) > 0 || len(mistyped) > 0 {
		t.Errorf("not found: %v; another arity: %v", missing, mistyped)
	}
}
