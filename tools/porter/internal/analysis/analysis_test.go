// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// goldenRoot is tools/porter/testdata/analysis.
func goldenRoot() string {
	_, file, _, _ := runtime.Caller(0)
	return filepath.Join(filepath.Dir(file), "..", "..", "testdata", "analysis")
}

// TestGolden runs the analysis goldens (the IR after every pass, facts included, and the two reports); with
// FLINT_ANALYSIS_UPDATE=1 it rewrites them for review.
func TestGolden(t *testing.T) {
	results, err := RunGolden(goldenRoot(), os.Getenv("FLINT_ANALYSIS_UPDATE") == "1")
	if err != nil {
		t.Fatal(err)
	}
	if len(results) < 3 {
		t.Fatalf("want at least three cases, got %d", len(results))
	}
	for _, r := range results {
		for _, d := range r.Diffs {
			t.Errorf("%s: %s (FLINT_ANALYSIS_UPDATE=1 go test ./internal/analysis rewrites the goldens)", r.Case, d)
		}
	}
}

// TestReportsFollowTheirSchemas: every key the goldens' reports write is a property of its schema
// (api/compiler/schema/fir-analysis-1.json, fir-hierarchy-1.json), at the top level and inside list elements.
func TestReportsFollowTheirSchemas(t *testing.T) {
	type schema struct {
		Properties map[string]struct {
			Properties map[string]any `json:"properties"`
			Items      struct {
				Properties map[string]any `json:"properties"`
			} `json:"items"`
		} `json:"properties"`
	}
	for _, report := range []string{"analysis", "hierarchy"} {
		var sc schema
		data, err := os.ReadFile(filepath.Join(goldenRoot(), "..", "..", "..", "..", "api", "compiler", "schema",
			"fir-"+report+"-1.json"))
		if err == nil {
			err = json.Unmarshal(data, &sc)
		}
		if err != nil {
			t.Fatal(err)
		}
		cases, _ := os.ReadDir(filepath.Join(goldenRoot(), "cases"))
		for _, c := range cases {
			var doc map[string]any
			data, err := os.ReadFile(filepath.Join(goldenRoot(), "cases", c.Name(), report+".json"))
			if err == nil {
				err = json.Unmarshal(data, &doc)
			}
			if err != nil {
				t.Fatal(err)
			}
			for k, v := range doc {
				p, ok := sc.Properties[k]
				if !ok {
					t.Errorf("%s/%s.json: %s is not in its schema", c.Name(), report, k)
					continue
				}
				check := func(obj map[string]any, props map[string]any) {
					for kk := range obj {
						if _, ok := props[kk]; !ok {
							t.Errorf("%s/%s.json: %s.%s is not in its schema", c.Name(), report, k, kk)
						}
					}
				}
				switch x := v.(type) {
				case map[string]any:
					check(x, p.Properties)
				case []any:
					for _, e := range x {
						if obj, ok := e.(map[string]any); ok {
							check(obj, p.Items.Properties)
						}
					}
				}
			}
		}
	}
}

// TestWorkersAreByteIdentical: the graph is built on 1 or 8 workers, and every artifact is the same.
func TestWorkersAreByteIdentical(t *testing.T) {
	cases, _ := os.ReadDir(filepath.Join(goldenRoot(), "cases"))
	for _, c := range cases {
		dir := filepath.Join(goldenRoot(), "cases", c.Name())
		one, err := RunCase(dir, 1)
		if err != nil {
			t.Fatal(err)
		}
		many, err := RunCase(dir, 8)
		if err != nil {
			t.Fatal(err)
		}
		if d := diff(one, many); len(d) > 0 {
			t.Errorf("%s: 1 and 8 workers differ: %v", c.Name(), d)
		}
	}
}

// libraryState runs load, world, hierarchy and pta over the library case at cutoff k.
func libraryState(t *testing.T, k int, extra ...*ir.Pass) *ir.State {
	t.Helper()
	dir := filepath.Join(goldenRoot(), "cases", "library")
	inputs, err := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	st := &ir.State{JTree: inputs, API: filepath.Join(dir, "api")}
	SessionOf(st).Opts.K = k
	passes := []string{ir.LoadName, ir.WorldName, HierarchyName, PTAName}
	reg := Registry()
	if len(extra) > 0 {
		all := append(append(ir.DefaultPasses(), HierarchyPass, PTAPass, CensusPass), extra...)
		if reg, err = ir.NewRegistry(all...); err != nil {
			t.Fatal(err)
		}
		for _, p := range extra {
			passes = append(passes, p.Name)
		}
	}
	if _, err := reg.Run(st, ir.Options{Passes: passes, Initial: []string{"jtree"}, Verify: true}); err != nil {
		t.Fatal(err)
	}
	return st
}

// facts collects the corpus's facts of a key by "<kind> <symbol or local>", in source order.
func facts(c *ir.Corpus, key string) map[string][]string {
	out := map[string][]string{}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			ir.Visit(d, func(n *ir.Node) bool {
				if v, ok := n.Facts[key]; ok {
					name := n.Sym
					if name == "" {
						name = n.Local
					}
					out[n.K+" "+name] = append(out[n.K+" "+name], v)
				}
				return true
			})
		}
	}
	return out
}

func has(t *testing.T, got map[string][]string, key, want string) {
	t.Helper()
	for _, v := range got[key] {
		if v == want {
			return
		}
	}
	t.Errorf("%s: want a fact %q, have %q", key, want, got[key])
}

// TestLibraryMode checks the facts the design promises on the library case: what an open entry, a private field, a
// local allocation, an escaped instance and a closed hierarchy each give.
func TestLibraryMode(t *testing.T) {
	st := libraryState(t, DefaultK)
	h, p := facts(st.Corpus, HierarchyName), facts(st.Corpus, PTAName)
	has(t, h, "Type T:g2.Shape", "type:open:always cone:open")
	has(t, h, "Type T:g2.Circle", "type:closed:final cone:closed")
	has(t, h, "Type T:g2.Square", "type:closed:inaccessible cone:closed")
	has(t, h, "Type T:g2.Token", "type:closed:sealed cone:closed")
	has(t, h, "Field F:g2.Registry.exposed:Lg2/Shape;", "writes:open:always")
	has(t, h, "Field F:g2.Registry.last:Lg2/Shape;", "writes:closed:private")
	has(t, h, "Method M:g2.Square.area()D",
		"entry:escaped:inaccessible-override targets:closed:closed-cone overrides:M:g2.Shape.area()D")

	// a private method nothing calls is unreachable; a local class's method escapes through Runnable
	has(t, p, "Method M:g2.Registry.unused()V", "unreachable")
	if v := p["Method M:g2.Registry$1Counter.run()V"]; len(v) > 0 {
		t.Errorf("Counter.run escapes as a Runnable and is reachable; facts %q", v)
	}
	// a private field written from two allocations; a call on it reaches both implementations
	has(t, p, "Field F:g2.Registry.last:Lg2/Shape;", "types:T:g2.Circle|T:g2.Square")
	has(t, p, "Call M:g2.Shape.area()D", "targets:M:g2.Circle.area()D|M:g2.Square.area()D")
	// a local allocation gives an exact receiver even through the open interface (POWA)
	has(t, p, "Call M:g2.Shape.area()D", "targets:M:g2.Circle.area()D")
	// an open parameter on an overridable method: code outside the analysis may run (L3)
	has(t, p, "Call M:g2.Shape.area()D", "targets:sat unknown")
	// the private helper only ever sees a Circle: the cast to Square never succeeds
	has(t, p, "Call M:g2.Square.area()D", "targets:none")
	// a lambda's functional method is the call's one target
	has(t, p, "Call M:java.util.function.Supplier.get()Ljava/lang/Object;",
		"exact:T:java.lang.String nonnull targets:M:g2.Registry$$Lambda@957.get()Ljava/lang/Object;")
	// a final record's open parameter is any instance of it: the only instantiated one
	has(t, p, "Local L1", "exact:T:g2.Point")
	// an application's subclass of an open abstract class runs its package-private helper through a final entry
	if v := p["Method M:g2.Base.helper()V"]; len(v) > 0 {
		t.Errorf("Base.helper runs on an outside subclass's instance and is reachable; facts %q", v)
	}
	// a record's implicit canonical constructor stores its parameters: from outside, any Shape
	has(t, p, "Field F:g2.Pair.shape:Lg2/Shape;", "open")
}

// TestCutoff: at k=0 (RTA's precision) the private field saturates; with no cutoff nothing does.
func TestCutoff(t *testing.T) {
	rta := facts(libraryState(t, 0).Corpus, PTAName)
	has(t, rta, "Field F:g2.Registry.last:Lg2/Shape;", "sat")
	inf := libraryState(t, -1)
	if n := SessionOf(inf).R.Stats.Saturated; n != 0 {
		t.Errorf("no cutoff: %d saturated flows", n)
	}
}

// TestI12 checks the fact plumbing: a node a pass builds in place of a stage-J node inherits its facts, and a pass
// that changes a fact breaks I12.
func TestI12(t *testing.T) {
	var old, replaced *ir.Node
	replace := &ir.Pass{Name: "replace", Version: 1, Run: func(s *ir.State) error {
		for _, u := range s.Corpus.Units {
			for _, d := range u.Decls {
				ir.Visit(d, func(n *ir.Node) bool {
					if replaced == nil && n.K == "Return" && n.X != nil && n.X.Facts[PTAName] != "" {
						old = n.X
						copied := *n.X
						copied.Facts = nil
						n.X = &copied
						replaced = n.X
					}
					return true
				})
			}
		}
		return nil
	}}
	st := libraryState(t, DefaultK, replace)
	if replaced == nil || replaced.Facts[PTAName] != old.Facts[PTAName] {
		t.Fatalf("the new node did not inherit its J origin's fact: %v", replaced)
	}
	if ps := ir.Verify(st.Corpus); len(ps) > 0 {
		t.Fatalf("inherited facts break the invariants:\n%s", ps)
	}
	mutate := &ir.Pass{Name: "mutate", Version: 1, Run: func(s *ir.State) error {
		for _, u := range s.Corpus.Units {
			for _, d := range u.Decls {
				ir.Visit(d, func(n *ir.Node) bool {
					if n.K == "Call" && n.Facts[PTAName] != "" {
						n.Facts[PTAName] = "exact:T:g2.Bogus"
						return false
					}
					return true
				})
			}
		}
		return nil
	}}
	dir := filepath.Join(goldenRoot(), "cases", "library")
	inputs, _ := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	st = &ir.State{JTree: inputs, API: filepath.Join(dir, "api")}
	reg, _ := ir.NewRegistry(append(ir.DefaultPasses(), HierarchyPass, PTAPass, mutate)...)
	_, err := reg.Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName, HierarchyName, PTAName, "mutate"},
		Initial: []string{"jtree"}, Verify: true})
	if err == nil || !strings.Contains(err.Error(), "I12") {
		t.Fatalf("a changed fact must break I12; got %v", err)
	}
}

// TestAppModeIsClosed: app mode's policy closes every corpus element (external types stay open).
func TestAppModeIsClosed(t *testing.T) {
	dir := filepath.Join(goldenRoot(), "cases", "library")
	inputs, _ := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	st := &ir.State{JTree: inputs, API: filepath.Join(dir, "api")}
	if _, err := ir.Default().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName},
		Initial: []string{"jtree"}}); err != nil {
		t.Fatal(err)
	}
	u, err := BuildUniverse(st.Corpus, st.API, "app")
	if err != nil {
		t.Fatal(err)
	}
	for _, ty := range u.Types {
		if ty.Node != nil && ty.Policy != "closed" {
			t.Errorf("%s: %s in app mode", ty.Sym, ty.Policy)
		}
	}
}

// TestSigs checks the erasure and substitution overriding relies on.
func TestSigs(t *testing.T) {
	b := bounds{{"T": "Ljava/lang/Comparable<TT;>;", "U": ""}}
	for in, want := range map[string]string{
		"TT;":                                   "Ljava/lang/Comparable;",
		"TU;":                                   "Ljava/lang/Object;",
		"[TT;":                                  "[Ljava/lang/Comparable;",
		"Ljava/util/Map<TK;TV;>.Entry<TK;TV;>;": "Ljava/util/Map$Entry;",
		"!+Ljava/lang/Number;":                  "Ljava/lang/Number;",
		"&Ljava/lang/Object;&Ljava/lang/Runnable;": "Ljava/lang/Object;",
		"N": "Ljava/lang/Object;",
	} {
		if got := eraseSig(in, b); got != want {
			t.Errorf("erase %s = %s, want %s", in, got, want)
		}
	}
	got := parseSig("Ljava/util/List<TE;>;").subst(map[string]*sig{"E": parseSig("Ljava/lang/String;")})
	if got.args[0].name != "java/lang/String" {
		t.Errorf("subst: %+v", got.args[0])
	}
	if p := descParams("(I[JLjava/lang/String;[[Ljava/lang/Object;)"); strings.Join(p, " ") !=
		"I [J Ljava/lang/String; [[Ljava/lang/Object;" {
		t.Errorf("descParams: %q", p)
	}
}

// TestWholeJDK is the G2 budget on the whole JDK corpus (graalvm-design.md section 5.2): the analysis within 10 s
// and 1 GB above the loaded corpus, and 1 worker and N workers byte-identical. FLINT_ANALYSIS_JDK names the
// corpus's jtree directory (the porter gate's .flint/cache/jtree/<digest>/openjdk-21.0.13); without it the test is
// skipped. Run it under tools/measure_queue.py hold.
func TestWholeJDK(t *testing.T) {
	dir := os.Getenv("FLINT_ANALYSIS_JDK")
	if dir == "" {
		t.Skip("FLINT_ANALYSIS_JDK names the whole-JDK jtree directory")
	}
	inputs, err := ir.ReadJTreeDir(dir)
	if err != nil {
		t.Fatal(err)
	}
	api := filepath.Join(goldenRoot(), "..", "..", "..", "..", "api")
	run := func(workers int) (*Session, []byte, string) {
		st := &ir.State{JTree: inputs, API: api}
		sess := SessionOf(st)
		sess.Opts.Workers = workers
		if _, err := Registry().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName, HierarchyName, PTAName},
			Initial: []string{"jtree"}}); err != nil {
			t.Fatal(err)
		}
		doc, err := sess.Doc(st.Corpus).Marshal()
		if err != nil {
			t.Fatal(err)
		}
		var all []string
		for k, vs := range facts(st.Corpus, PTAName) {
			for _, v := range vs {
				all = append(all, k+"="+v)
			}
		}
		for k, vs := range facts(st.Corpus, HierarchyName) {
			for _, v := range vs {
				all = append(all, k+"="+v)
			}
		}
		sort.Strings(all)
		return sess, doc, strings.Join(all, "\n")
	}
	one, doc1, facts1 := run(1)
	many, docN, factsN := run(runtime.GOMAXPROCS(0))
	if !bytes.Equal(doc1, docN) || facts1 != factsN {
		t.Errorf("1 worker and %d workers differ", runtime.GOMAXPROCS(0))
	}
	for _, s := range []*Session{one, many} {
		analysis := s.Timing["hierarchy"] + s.Timing["construct"] + s.Timing["solve"] + s.Timing["facts"]
		t.Logf("workers %d: analysis %s; heap live %d MB at start, %d MB allocated, +%d MB at peak in use, "+
			"+%d MB live after", s.Opts.Workers, analysis, s.Heap.Base>>20, s.Heap.Allocated>>20,
			s.Heap.PeakAbove>>20, (s.Heap.End-s.Heap.Base)>>20)
		if analysis.Seconds() > 10 {
			t.Errorf("the analysis took %s, over the 10 s budget", analysis)
		}
		// everything it allocated bounds the heap's growth above the loaded corpus, whenever collections run
		if s.Heap.Allocated > 1<<30 {
			t.Errorf("the analysis allocated %d MB: over the 1 GB above the loaded corpus", s.Heap.Allocated>>20)
		}
	}
}
