// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package analysis is the whole-library analysis before emit (coordination graalvm-design.md, ADR-037/038): G1's
// hierarchy index and extension policy, and G2's reachability and points-to analysis in library mode, after
// GraalVM native-image's production algorithm (type-based, context-insensitive, saturation at 20 types) with an open
// state for values that may come from outside the library. Its passes run on stage J, after world and before the
// lowering, and write their results as facts on the IR nodes (keys hierarchy and pta); lowering carries the facts to
// stage L (ir/facts.go, invariant I12). Nothing it computes changes generated code yet: O1 and O4 consume it later.
package analysis

import (
	"fmt"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"flint/tools/porter/internal/ir"
)

// The pass names.
const (
	HierarchyName = "hierarchy"
	PTAName       = "pta"
	CensusName    = "census"
)

// The analysis passes.
var (
	// HierarchyPass is G1: the universe, the hierarchy index and the extension policy of every type, method and
	// field, written as hierarchy facts.
	HierarchyPass = &ir.Pass{Name: HierarchyName, Version: 1, Needs: []string{"world"}, Gives: []string{"hierarchy"},
		After: []string{ir.WorldName}, Run: runHierarchy, Keeps: true}
	// PTAPass is G2: reachability from the library's entries and the points-to fixed point, written as pta facts.
	PTAPass = &ir.Pass{Name: PTAName, Version: 1, Needs: []string{"hierarchy"}, Gives: []string{"pta"},
		After: []string{HierarchyName}, Run: runPTA, Keeps: true}
	// CensusPass ranks the lowering's refusals (each pending member's first refusal) by the public entries that
	// reach them, beside the analysis's own unsupported features.
	CensusPass = &ir.Pass{Name: CensusName, Version: 1, Needs: []string{"pta", "lowered"}, Gives: []string{"census"},
		After: []string{ir.PendingName}, Run: runCensus, Keeps: true}
)

// Registry is the default passes and the analysis passes: flint-porter's registry.
func Registry() *ir.Registry {
	r, err := ir.NewRegistry(append(ir.DefaultPasses(), ir.O4Pass, HierarchyPass, PTAPass, CensusPass)...)
	if err != nil {
		panic(err)
	}
	return r
}

// Options are an analysis run's settings.
type Options struct {
	Mode    string // library (default) or app
	K       int    // the saturation cutoff (TypeFlowSaturationCutoff); < 0: none
	Workers int    // graph construction workers
}

// DefaultK is GraalVM's TypeFlowSaturationCutoff.
const DefaultK = 20

// Session is the analysis passes' state across a pipeline (ir.State.Analysis).
type Session struct {
	Opts      Options
	U         *Universe
	Tmpls     []*tmpl
	R         *Result
	Facts     FactCounts
	Hierarchy HierarchyCounts
	Lowering  map[string][2]string // a pending member's symbol -> its first refusal's form and detail (census)
	Census    []CensusRow
	Timing    map[string]time.Duration
	Heap      HeapUse
	sampler   *heapSampler
}

// HeapUse is the Go heap: live when the analysis started (the loaded corpus, after a collection), in use at its
// peak (garbage the collector had not yet reclaimed included, so it depends on when collections ran), live when
// it ended (what the facts and the result keep), and the bytes the analysis allocated in all. Allocated bounds the
// heap's growth above the loaded corpus whatever the collector does: it is the budget's measure.
type HeapUse struct {
	Base, End, Allocated uint64
	PeakAbove            uint64 // the peak in-use heap above the in-use heap at the start
}

// SessionOf is the state's session, created with the defaults.
func SessionOf(s *ir.State) *Session {
	if sess, ok := s.Analysis.(*Session); ok {
		return sess
	}
	sess := &Session{Opts: Options{Mode: "library", K: DefaultK, Workers: runtime.GOMAXPROCS(0)},
		Timing: map[string]time.Duration{}}
	s.Analysis = sess
	return sess
}

func stageJ(s *ir.State, pass string) error {
	if s.Corpus == nil || s.Corpus.Header.Stage != ir.StageJ {
		return fmt.Errorf("%s runs on stage J, after world and before the lowering", pass)
	}
	return nil
}

func runHierarchy(s *ir.State) error {
	if err := stageJ(s, HierarchyName); err != nil {
		return err
	}
	sess := SessionOf(s)
	sess.sampler = startSampler()
	start := time.Now()
	u, err := BuildUniverse(s.Corpus, s.API, sess.Opts.Mode)
	if err != nil {
		return err
	}
	sess.U = u
	sess.Hierarchy = u.WriteHierarchyFacts()
	sess.Timing["hierarchy"] = time.Since(start)
	s.Corpus.SealAnalysisFacts()
	return nil
}

func runPTA(s *ir.State) error {
	if err := stageJ(s, PTAName); err != nil {
		return err
	}
	sess := SessionOf(s)
	if sess.U == nil {
		return fmt.Errorf("pta needs the hierarchy pass")
	}
	if sess.Opts.Mode != "library" {
		return fmt.Errorf("pta: %s mode's roots (A1-A3) are G11's; only library mode is built", sess.Opts.Mode)
	}
	start := time.Now()
	sess.Tmpls = buildTemplates(sess.U, sess.Opts.Workers)
	sess.Timing["construct"] = time.Since(start)
	start = time.Now()
	sess.R = solve(sess.U, sess.Tmpls, sess.Opts.K)
	sess.Timing["solve"] = time.Since(start)
	start = time.Now()
	sess.Facts = sess.R.WriteFacts()
	sess.Timing["facts"] = time.Since(start)
	s.Corpus.SealAnalysisFacts()
	sess.Heap = sess.sampler.stop()
	return nil
}

func runCensus(s *ir.State) error {
	sess := SessionOf(s)
	if sess.R == nil {
		return fmt.Errorf("census needs the pta pass")
	}
	sess.Lowering = map[string][2]string{}
	for _, u := range s.Corpus.Units {
		for _, d := range u.Decls {
			ir.Visit(d, func(n *ir.Node) bool {
				if n.K == "Type" {
					for _, m := range n.Members {
						if m.K == "Refused" && m.Sym != "" && strings.HasPrefix(m.Sym, "M:") {
							sess.Lowering[m.Sym] = [2]string{m.Form, m.Why}
						}
					}
				}
				return true
			})
		}
	}
	return nil
}

// ---- G1's facts and report ----

// HierarchyCounts are the elements classified, by kind and policy.
type HierarchyCounts struct {
	Types, Methods, Fields map[string]int // "<policy>:<condition>" -> count
}

func (u *Universe) typeFact(t *Type) string {
	f := "type:" + t.Policy + ":" + t.When
	switch {
	case !t.ConeOpen:
		f += " cone:closed"
	case t.ConeVia == t.ID:
		f += " cone:open"
	default:
		f += " cone:open:" + u.Types[t.ConeVia].Sym
	}
	return f
}

func (u *Universe) methodFact(m *Method) string {
	f := "entry:" + m.Entry + ":" + m.EntryWhen + " targets:" + m.Targets + ":" + m.TargetsWhen
	if len(m.overrides) > 0 {
		syms := make([]string, len(m.overrides))
		for i, o := range m.overrides {
			syms[i] = u.Methods[o].Sym
		}
		f += " overrides:" + strings.Join(syms, "|")
	}
	if m.overriders > 0 {
		f += " overriders:" + strconv.Itoa(m.overriders)
	}
	return f
}

// WriteHierarchyFacts writes each corpus declaration's class in the hierarchy facts and counts the policies.
func (u *Universe) WriteHierarchyFacts() HierarchyCounts {
	c := HierarchyCounts{Types: map[string]int{}, Methods: map[string]int{}, Fields: map[string]int{}}
	set := func(n *ir.Node, v string) {
		if n.Facts == nil {
			n.Facts = map[string]string{}
		}
		n.Facts[HierarchyName] = v
	}
	for _, t := range u.Types {
		if t.Node == nil || t.is(tLambda) {
			continue
		}
		set(t.Node, u.typeFact(t))
		c.Types[t.Policy+":"+t.When]++
	}
	for _, m := range u.Methods {
		if m.Node == nil || m.kind == mLambda || m.Entry == "" {
			continue
		}
		set(m.Node, u.methodFact(m))
		c.Methods["entry "+m.Entry+":"+m.EntryWhen]++
		c.Methods["targets "+m.Targets+":"+m.TargetsWhen]++
	}
	for _, f := range u.Fields {
		if f.Node == nil || f.Writes == "" {
			continue
		}
		set(f.Node, "writes:"+f.Writes+":"+f.WritesWhen)
		c.Fields[f.Writes+":"+f.WritesWhen]++
	}
	return c
}

// HierarchyDoc is the hierarchy report (flint.fir-hierarchy/1): every corpus type, method and field with its policy.
type HierarchyDoc struct {
	Schema  string     `json:"schema"`
	Mode    string     `json:"mode"`
	Types   []HierType `json:"types"`
	Methods []HierElem `json:"methods"`
	Fields  []HierElem `json:"fields"`
}

// HierType is one type of the hierarchy report.
type HierType struct {
	Sym        string   `json:"sym"`
	Super      string   `json:"super,omitempty"`
	Interfaces []string `json:"interfaces,omitempty"`
	Subtypes   int      `json:"subtypes,omitempty"`
	Fact       string   `json:"fact"`
}

// HierElem is one method or field of the hierarchy report.
type HierElem struct {
	Sym  string `json:"sym"`
	Fact string `json:"fact"`
}

// HierarchyReport is the report's content.
func (u *Universe) HierarchyReport() *HierarchyDoc {
	d := &HierarchyDoc{Schema: "flint.fir-hierarchy/1", Mode: u.Mode}
	for _, t := range u.Types {
		if t.Node == nil || t.is(tLambda) {
			continue
		}
		ht := HierType{Sym: t.Sym, Subtypes: len(t.Subs), Fact: u.typeFact(t)}
		if t.Super != none {
			ht.Super = u.Types[t.Super].Sym
		}
		for _, i := range t.Ifaces {
			ht.Interfaces = append(ht.Interfaces, u.Types[i].Sym)
		}
		d.Types = append(d.Types, ht)
	}
	for _, m := range u.Methods {
		if m.Node != nil && m.kind != mLambda && m.Entry != "" {
			d.Methods = append(d.Methods, HierElem{Sym: m.Sym, Fact: u.methodFact(m)})
		}
	}
	for _, f := range u.Fields {
		if f.Node != nil && f.Writes != "" {
			d.Fields = append(d.Fields, HierElem{Sym: f.Sym, Fact: "writes:" + f.Writes + ":" + f.WritesWhen})
		}
	}
	return d
}

// MarshalLines writes a document canonically with each list element on its own line (the lists named here).
func marshalLines(v any, lists map[string]func() []any) ([]byte, error) {
	head, err := ir.Marshal(v)
	if err != nil {
		return nil, err
	}
	if len(lists) == 0 {
		return head, nil
	}
	var names []string
	for k := range lists {
		names = append(names, k)
	}
	sort.Strings(names)
	var b strings.Builder
	b.WriteString(strings.TrimSuffix(strings.TrimSuffix(string(head), "\n"), "}"))
	for _, name := range names {
		items := lists[name]()
		if len(items) == 0 {
			continue
		}
		b.WriteString(",\n\"" + name + "\":[\n")
		for i, it := range items {
			e, err := ir.Marshal(it)
			if err != nil {
				return nil, err
			}
			if i > 0 {
				b.WriteString(",\n")
			}
			b.WriteString(strings.TrimSuffix(string(e), "\n"))
		}
		b.WriteString("\n]")
	}
	b.WriteString("}\n")
	return []byte(b.String()), nil
}

// MarshalHierarchy writes the hierarchy report: its header, then types, methods and fields one per line.
func MarshalHierarchy(d *HierarchyDoc) ([]byte, error) {
	head := &HierarchyDoc{Schema: d.Schema, Mode: d.Mode}
	return marshalLines(head, map[string]func() []any{
		"fields": func() []any {
			out := make([]any, len(d.Fields))
			for i := range d.Fields {
				out[i] = &d.Fields[i]
			}
			return out
		},
		"methods": func() []any {
			out := make([]any, len(d.Methods))
			for i := range d.Methods {
				out[i] = &d.Methods[i]
			}
			return out
		},
		"types": func() []any {
			out := make([]any, len(d.Types))
			for i := range d.Types {
				out[i] = &d.Types[i]
			}
			return out
		},
	})
}

// ---- the heap sampler (the 1 GB budget) ----

type heapSampler struct {
	mu         sync.Mutex
	use        HeapUse
	inUse      uint64 // at the start, after a collection
	peak       uint64
	totalAlloc uint64
	done       chan struct{}
	wg         sync.WaitGroup
}

func totalAlloc() uint64 {
	var ms runtime.MemStats
	runtime.ReadMemStats(&ms)
	return ms.TotalAlloc
}

func heapInUse() uint64 {
	var ms runtime.MemStats
	runtime.ReadMemStats(&ms)
	return ms.HeapInuse
}

func liveHeap() uint64 {
	runtime.GC()
	var ms runtime.MemStats
	runtime.ReadMemStats(&ms)
	return ms.HeapAlloc
}

func startSampler() *heapSampler {
	h := &heapSampler{done: make(chan struct{})}
	h.use.Base = liveHeap()
	h.inUse = heapInUse()
	h.peak = h.inUse
	h.totalAlloc = totalAlloc()
	h.wg.Add(1)
	go func() {
		defer h.wg.Done()
		tick := time.NewTicker(20 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-h.done:
				return
			case <-tick.C:
				if v := heapInUse(); v > 0 {
					h.mu.Lock()
					if v > h.peak {
						h.peak = v
					}
					h.mu.Unlock()
				}
			}
		}
	}()
	return h
}

func (h *heapSampler) stop() HeapUse {
	if h == nil {
		return HeapUse{}
	}
	close(h.done)
	h.wg.Wait()
	h.use.Allocated = totalAlloc() - h.totalAlloc
	if v := heapInUse(); v > h.peak {
		h.peak = v
	}
	h.use.PeakAbove = h.peak - h.inUse
	h.use.End = liveHeap()
	return h.use
}
