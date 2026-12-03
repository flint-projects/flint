// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// The printer goldens (ADR-037 Phase B, B8), language-neutral data under tools/porter/testdata/ir/print/:
//
//	<case>/case.json      flint.fir-print/1: the expected error, for a form with no D spelling (or an invariant
//	                      the checker refuses first, "verify: ...")
//	<case>/fir/           a stage-L flint.fir/1 corpus (corpus.json, world.json, <unit>.json)
//	<case>/d/<module>.d.expected  each D module the corpus prints, by module path (not *.d, which the porter gate
//	                      and the D tools read as source)
//	<case>/derived.json   flint.fir-derived/1: each unit's rows, pending members, unwritten bodies and imports
//	<case>/facts.json     flint.fir-facts/1: each type's D facts, and the Facts a batch type's derivation reads
//
// FLINT_IR_UPDATE=1 rewrites the expected files for review.

const printGoldenRoot = "../../testdata/ir/print"

// PrintCase is case.json.
type PrintCase struct {
	Schema string `json:"schema"`
	Error  string `json:"error,omitempty"`
}

type rowDoc struct {
	Element string   `json:"element"`
	Status  string   `json:"status"`
	Rules   []string `json:"rules,omitempty"`
}

type pendingDoc struct {
	Element string `json:"element"`
	Why     string `json:"why"`
}

type derivedDoc struct {
	Unit       string       `json:"unit"`
	Name       string       `json:"name"`
	Rows       []rowDoc     `json:"rows,omitempty"`
	Pending    []pendingDoc `json:"pending,omitempty"`
	Bodies     []string     `json:"bodies,omitempty"`
	Imports    []string     `json:"imports,omitempty"`
	TypeParams []string     `json:"typeParams,omitempty"`
}

type derivedFile struct {
	Schema string        `json:"schema"`
	Units  []*derivedDoc `json:"units"`
}

type sigDoc struct {
	Returns string   `json:"returns"`
	Params  []string `json:"params,omitempty"`
}

type dfactsDoc struct {
	Kind     string              `json:"kind"`
	Ctors    [][]string          `json:"ctors,omitempty"`
	Members  []string            `json:"members,omitempty"`
	Defaults bool                `json:"defaults,omitempty"`
	Sigs     map[string][]sigDoc `json:"sigs,omitempty"`
	Bases    []string            `json:"bases,omitempty"`
}

type assembledDoc struct {
	Base        string              `json:"base,omitempty"`
	Implemented []string            `json:"implemented,omitempty"`
	Overloads   [][]string          `json:"overloads,omitempty"`
	Members     []string            `json:"members,omitempty"`
	DDefaults   []string            `json:"dDefaults,omitempty"`
	Methods     map[string][]sigDoc `json:"methods,omitempty"`
}

type factsFile struct {
	Schema    string                   `json:"schema"`
	Symbols   map[string]*dfactsDoc    `json:"symbols"`
	Assembled map[string]*assembledDoc `json:"assembled,omitempty"`
}

func sigDocs(sigs []DSig) []sigDoc {
	out := make([]sigDoc, len(sigs))
	for i, s := range sigs {
		out[i] = sigDoc{s.Returns, s.Params}
	}
	return out
}

// printCase prints a case's corpus: its modules by path, derived.json and facts.json, or the first error.
func printCase(c *ir.Corpus) (map[string][]byte, error) {
	p := &Printer{}
	out := map[string][]byte{}
	byModule := map[string][]*ir.Unit{}
	for _, u := range c.Units {
		byModule[u.DModule] = append(byModule[u.DModule], u)
	}
	for _, module := range sortedKeys(func() map[string]bool {
		m := map[string]bool{}
		for k := range byModule {
			m[k] = true
		}
		return m
	}()) {
		text, err := p.ModuleText(byModule[module])
		if err != nil {
			return nil, err
		}
		out["d/"+strings.ReplaceAll(module, ".", "/")+".d.expected"] = []byte(text)
	}
	derived := &derivedFile{Schema: "flint.fir-derived/1"}
	for _, u := range c.Units {
		d, err := p.DerivedFromIR(u)
		if err != nil {
			return nil, err
		}
		doc := &derivedDoc{Unit: u.Name, Name: d.Name, Bodies: d.Bodies, TypeParams: d.TypeParams}
		for _, k := range d.RowKeys {
			doc.Rows = append(doc.Rows, rowDoc{k, d.Rows[k].Status, d.Rows[k].Rules})
		}
		for _, k := range d.pendingOrder {
			doc.Pending = append(doc.Pending, pendingDoc{k, d.Pending[k]})
		}
		for _, k := range d.Imports.Keys {
			doc.Imports = append(doc.Imports, k+"="+d.Imports.M[k])
		}
		derived.Units = append(derived.Units, doc)
	}
	data, err := ir.Marshal(derived)
	if err != nil {
		return nil, err
	}
	out["derived.json"] = data
	facts := NewIRFacts(c.Units)
	ff := &factsFile{Schema: "flint.fir-facts/1", Symbols: map[string]*dfactsDoc{}, Assembled: map[string]*assembledDoc{}}
	lookup := func(s string) (DFacts, bool) { return facts.Facts(s) }
	for _, u := range c.Units {
		t := u.Decls[0]
		sym := SymbolOf(u, t)
		f, _ := facts.Facts(sym)
		doc := &dfactsDoc{Kind: f.Kind, Ctors: f.Ctors, Members: f.Members, Defaults: f.Defaults, Bases: f.Bases,
			Sigs: map[string][]sigDoc{}}
		for name, sigs := range f.Sigs {
			doc.Sigs[name] = sigDocs(sigs)
		}
		ff.Symbols[sym] = doc
		if len(t.Bases) == 0 || t.DKind == "enum" {
			continue
		}
		// the base class, then the interfaces: a base the batch declares as an interface is one
		base, implemented := "", []string(nil)
		for i, b := range t.Bases {
			s := facts.Resolve(u, t, b)
			if bf, ok := facts.Facts(s); i == 0 && t.DKind == "class" && (!ok || bf.Kind == "class") {
				base = s
				continue
			}
			implemented = append(implemented, s)
		}
		a := AssembleFacts(base, implemented, lookup)
		ad := &assembledDoc{Base: base, Implemented: implemented, Overloads: a.Overloads, Members: sortedKeys(a.Members),
			DDefaults: sortedKeys(a.DDefaults), Methods: map[string][]sigDoc{}}
		for name, sigs := range a.Methods {
			ad.Methods[name] = sigDocs(sigs)
		}
		ff.Assembled[u.Name] = ad
	}
	if data, err = ir.Marshal(ff); err != nil {
		return nil, err
	}
	out["facts.json"] = data
	return out, nil
}

func TestPrintGolden(t *testing.T) {
	update := os.Getenv("FLINT_IR_UPDATE") != ""
	cases, err := os.ReadDir(printGoldenRoot)
	if err != nil {
		t.Fatal(err)
	}
	if len(cases) == 0 {
		t.Fatal("no printer goldens")
	}
	for _, e := range cases {
		dir := filepath.Join(printGoldenRoot, e.Name())
		t.Run(e.Name(), func(t *testing.T) {
			var pc PrintCase
			data, err := os.ReadFile(filepath.Join(dir, "case.json"))
			if err != nil {
				t.Fatal(err)
			}
			if err := json.Unmarshal(data, &pc); err != nil || pc.Schema != "flint.fir-print/1" {
				t.Fatalf("case.json: %v %q", err, pc.Schema)
			}
			c, err := ir.ReadDir(filepath.Join(dir, "fir"))
			if err != nil {
				t.Fatal(err)
			}
			if c.Header.Stage != ir.StageL {
				t.Fatalf("stage %s, want L", c.Header.Stage)
			}
			var got map[string][]byte
			if ps := ir.Verify(c); len(ps) > 0 {
				// a negative case may stop at the checker: the printer never sees a corpus that breaks an invariant
				err = fmt.Errorf("verify: %s", ps[0])
			} else {
				got, err = printCase(c)
			}
			if pc.Error != "" || err != nil {
				msg := ""
				if err != nil {
					msg = err.Error()
				}
				if msg != pc.Error {
					t.Fatalf("error %q, want %q", msg, pc.Error)
				}
				return
			}
			want := map[string][]byte{}
			for _, sub := range []string{"d", "derived.json", "facts.json"} {
				filepath.WalkDir(filepath.Join(dir, sub), func(path string, d os.DirEntry, err error) error {
					if err == nil && !d.IsDir() {
						rel, _ := filepath.Rel(dir, path)
						want[filepath.ToSlash(rel)], _ = os.ReadFile(path)
					}
					return nil
				})
			}
			if update {
				os.RemoveAll(filepath.Join(dir, "d"))
				for name, data := range got {
					path := filepath.Join(dir, filepath.FromSlash(name))
					os.MkdirAll(filepath.Dir(path), 0o755)
					if err := os.WriteFile(path, data, 0o644); err != nil {
						t.Fatal(err)
					}
				}
				return
			}
			var names []string
			for name := range got {
				names = append(names, name)
			}
			for name := range want {
				if _, ok := got[name]; !ok {
					names = append(names, name)
				}
			}
			sort.Strings(names)
			for _, name := range names {
				if !bytes.Equal(got[name], want[name]) {
					t.Errorf("%s differs (FLINT_IR_UPDATE=1 rewrites it):\n--- got\n%s\n--- want\n%s", name, got[name],
						want[name])
				}
			}
		})
	}
}

// TestPrintGoldenCoverage is B8's done criterion: every node kind stage L admits is printed by some golden.
func TestPrintGoldenCoverage(t *testing.T) {
	seen := map[string]bool{}
	cases, err := os.ReadDir(printGoldenRoot)
	if err != nil {
		t.Fatal(err)
	}
	for _, e := range cases {
		c, err := ir.ReadDir(filepath.Join(printGoldenRoot, e.Name(), "fir"))
		if err != nil {
			t.Fatal(err)
		}
		for _, u := range c.Units {
			for _, d := range u.Decls {
				ir.Walk(d, "", func(_ string, n *ir.Node) bool {
					seen[n.K] = true
					for _, a := range n.Annotations {
						seen[a.K] = true
					}
					return true
				})
			}
		}
	}
	for _, k := range ir.Kinds {
		if k.InStage(ir.StageL) && !seen[k.Kind] {
			t.Errorf("no printer golden holds a %s", k.Kind)
		}
	}
}

// TestPrintGoldenDfmt: every printed golden module is the pinned dfmt's fixed point, so a printed region never needs
// a formatter pass (wrap.go). It needs the checkout's .tools.
func TestPrintGoldenDfmt(t *testing.T) {
	root, _ := filepath.Abs("../../../..")
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err != nil {
		t.Skip("no pinned dfmt in .tools")
	}
	n := 0
	filepath.WalkDir(printGoldenRoot, func(path string, d os.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".d.expected") {
			return err
		}
		n++
		data, _ := os.ReadFile(path)
		formatted, err := formatter.run(root, string(data))
		if err != nil {
			t.Fatal(err)
		}
		if formatted != string(data) {
			t.Errorf("%s is not dfmt's fixed point:\n%s", path, formatted)
		}
		return nil
	})
	if n == 0 {
		t.Fatal("no printed goldens")
	}
}
