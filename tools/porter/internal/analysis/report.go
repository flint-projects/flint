// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"bytes"
	"fmt"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
)

// What the analysis gives (graalvm-design.md sections 3, 4.2 and 10): facts on the stage-J nodes (key pta), the
// reach sets, the call graph, the module edges compile-library's DAG takes, the precision table and the
// reachability-weighted census of unsupported features.

// stateFact is a flow's state as a fact: exact:T, types:T|T, sat or open, then nonnull when null never reaches it.
func (r *Result) stateFact(f int32) string {
	fl := &r.flows[f]
	var parts []string
	switch fl.mode {
	case modeOpen:
		parts = append(parts, "open")
	case modeSat:
		parts = append(parts, "sat")
	default:
		switch len(fl.types) {
		case 0:
			if fl.null {
				return "null"
			}
			return "empty"
		case 1:
			parts = append(parts, "exact:"+r.U.Types[fl.types[0]].Sym)
		default:
			syms := make([]string, len(fl.types))
			for i, t := range fl.types {
				syms[i] = r.U.Types[t].Sym
			}
			parts = append(parts, "types:"+strings.Join(syms, "|"))
		}
	}
	if !fl.null {
		parts = append(parts, "nonnull")
	}
	return strings.Join(parts, " ")
}

// invokeFact is a call's targets: targets:M|M (at most K), targets:sat, targets:none, and unknown when code outside
// the analysis may run.
func (r *Result) invokeFact(i int32) string {
	inv := &r.invokes[i]
	var parts []string
	switch {
	case inv.sat:
		parts = append(parts, "targets:sat")
	case len(inv.callees) == 0:
		parts = append(parts, "targets:none")
	case len(inv.callees) > r.K && r.K < 64:
		parts = append(parts, "targets:"+strconv.Itoa(len(inv.callees)))
	default:
		syms := make([]string, len(inv.callees))
		for k, c := range inv.callees {
			syms[k] = r.U.Methods[c].Sym
		}
		parts = append(parts, "targets:"+strings.Join(syms, "|"))
	}
	if r.unknownAt(i) {
		parts = append(parts, "unknown")
	}
	return strings.Join(parts, " ")
}

// FactCounts are the facts written, by kind.
type FactCounts struct {
	Nodes       int `json:"nodes"`
	Exact       int `json:"exact"`
	Types       int `json:"types"`
	Saturated   int `json:"saturated"`
	Open        int `json:"open"`
	NullOnly    int `json:"nullOnly"`
	Empty       int `json:"empty"`
	NonNull     int `json:"nonNull"`
	Calls       int `json:"calls"`
	Unreachable int `json:"unreachable"`
}

// WriteFacts writes the pta facts on the corpus's nodes and returns their counts.
func (r *Result) WriteFacts() FactCounts {
	var fc FactCounts
	type nodeFacts struct {
		value int32
		inv   int32
	}
	facts := map[*ir.Node]*nodeFacts{}
	var order []*ir.Node
	get := func(n *ir.Node) *nodeFacts {
		nf := facts[n]
		if nf == nil {
			nf = &nodeFacts{value: -1, inv: -1}
			facts[n] = nf
			order = append(order, n)
		}
		return nf
	}
	for id, t := range r.tmpls {
		if t == nil || !r.reached[id] {
			continue
		}
		base := r.mflows[id].base
		for _, mk := range t.marks {
			nf := get(mk.node)
			if nf.value < 0 {
				nf.value = base + mk.flow
			}
		}
		for k := range t.invokes {
			ti := &t.invokes[k]
			if ti.implicit || ti.site == nil || ti.site.K != "Call" {
				continue
			}
			if i, ok := r.invokeOf[ti]; ok {
				get(ti.site).inv = i
			}
		}
	}
	set := func(n *ir.Node, v string) {
		if n.Facts == nil {
			n.Facts = map[string]string{}
		}
		n.Facts["pta"] = v
	}
	for _, n := range order {
		nf := facts[n]
		var parts []string
		if nf.value >= 0 {
			v := r.stateFact(nf.value)
			parts = append(parts, v)
			switch {
			case strings.HasPrefix(v, "exact:"):
				fc.Exact++
			case strings.HasPrefix(v, "types:"):
				fc.Types++
			case strings.HasPrefix(v, "sat"):
				fc.Saturated++
			case strings.HasPrefix(v, "open"):
				fc.Open++
			case v == "null":
				fc.NullOnly++
			case v == "empty":
				fc.Empty++
			}
			if strings.HasSuffix(v, "nonnull") {
				fc.NonNull++
			}
		}
		if nf.inv >= 0 {
			parts = append(parts, r.invokeFact(nf.inv))
			fc.Calls++
		}
		set(n, strings.Join(parts, " "))
		fc.Nodes++
	}
	for _, m := range r.U.Methods {
		if m.Node != nil && m.kind != mLambda && !r.reached[m.ID] {
			set(m.Node, "unreachable")
			fc.Unreachable++
			fc.Nodes++
		}
	}
	for _, f := range r.U.Fields {
		if f.Node == nil || r.field[f.ID] < 0 {
			continue
		}
		set(f.Node, r.stateFact(r.field[f.ID]))
		fc.Nodes++
	}
	for _, t := range r.U.Types {
		if t.Node != nil && !t.is(tLambda) && r.instantiated.has(int(t.ID)) {
			set(t.Node, "instantiated")
			fc.Nodes++
		}
	}
	return fc
}

// Precision is one row of the precision table (graalvm-design.md section 5.2): what O1 could use at a cutoff.
type Precision struct {
	K                  string `json:"k"`
	ReachedMethods     int    `json:"reachedMethods"`
	VirtualSites       int    `json:"virtualSites"`
	Devirtualizable    int    `json:"devirtualizable"`
	UnknownSites       int    `json:"unknownSites"`
	Casts              int    `json:"casts"`
	CastsDecided       int    `json:"castsDecided"`
	InstanceOfs        int    `json:"instanceOfs"`
	InstanceOfsDecided int    `json:"instanceOfsDecided"`
	NullChecks         int    `json:"nullChecks"`
	NullChecksRemoved  int    `json:"nullChecksRemovable"`
	Saturated          int    `json:"saturatedFlows"`
	Open               int    `json:"openFlows"`
	Flows              int    `json:"flows"`
}

// decided reports whether a check's outcome is fixed: every type of the operand passes, or none does.
func (r *Result) decided(f int32, typ TypeID, instanceOf bool) bool {
	fl := &r.flows[f]
	if fl.mode != modeSet || typ == none {
		return false
	}
	all, no := true, true
	for _, t := range fl.types {
		switch r.U.assignable(t, typ) {
		case 1:
			no = false
		case -1:
			all = false
		default:
			return false
		}
	}
	if len(fl.types) == 0 {
		return true // only null, or dead
	}
	if instanceOf && all && fl.null {
		return false // null instanceof T is false: the outcome depends on the value
	}
	return all || no
}

// PrecisionRow measures the solved result.
func (r *Result) PrecisionRow(k string) Precision {
	p := Precision{K: k, Saturated: r.Stats.Saturated, Open: r.Stats.Open, Flows: r.Stats.Flows}
	for id, ok := range r.reached {
		if ok && r.U.Methods[id].kind != mLambda {
			p.ReachedMethods++
		}
	}
	for i := range r.invokes {
		inv := &r.invokes[i]
		ti := inv.tmpl
		if ti.implicit || ti.direct || ti.site == nil || ti.site.K != "Call" {
			continue
		}
		if tm := r.U.Methods[ti.target]; tm.static || tm.private {
			continue
		}
		p.VirtualSites++
		switch {
		case r.unknownAt(int32(i)):
			p.UnknownSites++
		case !inv.sat && len(inv.callees) == 1:
			p.Devirtualizable++
		}
	}
	for id, t := range r.tmpls {
		if t == nil || !r.reached[id] {
			continue
		}
		base := r.mflows[id].base
		for _, c := range t.checks {
			f := base + c.flow
			switch c.kind {
			case 'c':
				p.Casts++
				if r.decided(f, c.typ, false) {
					p.CastsDecided++
				}
			case 'i':
				p.InstanceOfs++
				if r.decided(f, c.typ, true) {
					p.InstanceOfsDecided++
				}
			case 'n':
				p.NullChecks++
				if !r.flows[f].null {
					p.NullChecksRemoved++
				}
			}
		}
	}
	return p
}

// ---- reach sets, call graph and module edges ----

// Reach are the reach sets by symbol.
type Reach struct {
	Methods       int      `json:"methods"`
	Types         int      `json:"types"`
	Instantiated  int      `json:"instantiated"`
	FieldsRead    int      `json:"fieldsRead"`
	FieldsWritten int      `json:"fieldsWritten"`
	Entries       int      `json:"entries"`
	Unreachable   []string `json:"unreachable"` // corpus methods nothing reaches
}

// ReachSets summarizes reachability.
func (r *Result) ReachSets() Reach {
	var out Reach
	for id, ok := range r.reached {
		m := r.U.Methods[id]
		if ok {
			if m.kind != mLambda {
				out.Methods++
			}
		} else if m.Node != nil && m.kind != mLambda {
			out.Unreachable = append(out.Unreachable, m.Sym)
		}
	}
	out.Types = r.typeReached.count()
	out.Instantiated = r.instantiated.count()
	out.FieldsRead, out.FieldsWritten = r.fieldRead.count(), r.fieldWritten.count()
	out.Entries = len(r.entries)
	return out
}

// Edge is a module (unit) dependency edge: names (what reachable code names: callees as javac chose them, fields,
// allocated, cast and tested types) or links (the methods a call dispatches to).
type Edge struct {
	From  string `json:"from"`
	To    string `json:"to"`
	Kind  string `json:"kind"`
	Count int    `json:"count"`
}

// ModuleEdges are the unit-to-unit edges of reachable code, sorted.
func (r *Result) ModuleEdges() []Edge {
	count := map[[3]string]int{}
	unitOf := func(t TypeID) string {
		if t == none {
			return ""
		}
		return r.U.Types[t].Unit
	}
	for id, t := range r.tmpls {
		if t == nil || !r.reached[id] {
			continue
		}
		from := unitOf(r.U.Methods[id].Owner)
		if from == "" {
			continue
		}
		for _, n := range t.names {
			if to := unitOf(n); to != "" && to != from {
				count[[3]string{from, to, "names"}]++
			}
		}
	}
	for i := range r.invokes {
		inv := &r.invokes[i]
		from := unitOf(r.U.Methods[inv.caller].Owner)
		callees := inv.callees
		if inv.sat {
			callees = r.sats[r.satOf[inv.tmpl.target]].callees
		}
		for _, c := range callees {
			if to := unitOf(r.U.Methods[c].Owner); to != "" && from != "" && to != from {
				count[[3]string{from, to, "links"}]++
			}
		}
	}
	out := make([]Edge, 0, len(count))
	for k, n := range count {
		out = append(out, Edge{From: k[0], To: k[1], Kind: k[2], Count: n})
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.From != b.From {
			return a.From < b.From
		}
		if a.To != b.To {
			return a.To < b.To
		}
		return a.Kind < b.Kind
	})
	return out
}

// CallEdges are the call graph, caller to callees, by symbol.
type CallEdges struct {
	Caller  string   `json:"caller"`
	Callees []string `json:"callees"`
}

// CallGraph is the call graph over reached methods, sorted.
func (r *Result) CallGraph() []CallEdges {
	var out []CallEdges
	for id := range r.U.Methods {
		set := r.calls[MethodID(id)]
		if len(set) == 0 {
			continue
		}
		ids := make([]MethodID, 0, len(set))
		for c := range set {
			ids = append(ids, c)
		}
		sort.Slice(ids, func(i, j int) bool { return ids[i] < ids[j] })
		ce := CallEdges{Caller: r.U.Methods[id].Sym}
		for _, c := range ids {
			ce.Callees = append(ce.Callees, r.U.Methods[c].Sym)
		}
		out = append(out, ce)
	}
	return out
}

// ---- the census of unsupported features, weighted by reachability ----

// CensusRow is one unsupported feature: how many reached members have it, how many public entries reach one of
// them, and one shortest trace from an entry.
type CensusRow struct {
	Feature string   `json:"feature"`
	Layer   string   `json:"layer"` // analysis: seen on stage J; lowering: a pending member's first refusal
	Members int      `json:"members"`
	Entries int      `json:"entries"`
	Example string   `json:"example"`
	Site    string   `json:"site,omitempty"` // what the example uses: the callee, the native method, the refused form
	Trace   []string `json:"trace"`
}

// features are the unsupported features the analysis sees in reached code (stage J): native methods and callees
// outside the library without a usable engine binding, and forms the loader refused.
func (r *Result) features() map[MethodID]map[string]string {
	out := map[MethodID]map[string]string{}
	add := func(m MethodID, f, site string) {
		if out[m] == nil {
			out[m] = map[string]string{}
		}
		if _, ok := out[m][f]; !ok {
			out[m][f] = site
		}
	}
	for id, ok := range r.reached {
		m := r.U.Methods[id]
		if !ok || m.Node == nil {
			continue
		}
		if m.native && !r.U.bindings[m.element] {
			add(MethodID(id), "native method without an engine binding", m.Sym)
		}
	}
	for id, t := range r.tmpls {
		if t == nil || !r.reached[id] {
			continue
		}
		for _, n := range t.refused {
			add(MethodID(id), "load refusal: "+n.Form, strings.TrimSpace(n.Form+" "+n.Why))
		}
		for k := range t.invokes {
			ti := &t.invokes[k]
			if ti.site == nil || ti.target == none {
				continue
			}
			tm := r.U.Methods[ti.target]
			if tm.kind != mExternal {
				continue
			}
			if strings.HasPrefix(tm.Sym, "M:Array.") {
				continue // javac's array members (clone): the language's, not a library callee
			}
			if s := r.U.world[tm.Sym]; s != nil && s.Status != ir.StatusMapped && !r.U.bindings[s.Element] {
				owner := strings.TrimPrefix(tm.Sym, "M:")
				if i := strings.IndexByte(owner, '('); i >= 0 {
					owner = owner[:i]
				}
				if i := strings.LastIndexByte(owner, '.'); i >= 0 {
					owner = owner[:i]
				}
				add(MethodID(id), s.Status+" callee outside the library: "+owner, tm.Sym)
			}
		}
	}
	return out
}

// Census ranks features by the public entries that reach them. lowering adds a pending member's first refusal per
// method symbol (the lowering's own census): its form, and its detail as the site.
func (r *Result) Census(lowering map[string][2]string) []CensusRow {
	feats := r.features()
	layer := map[string]string{}
	for _, fs := range feats {
		for f := range fs {
			layer[f] = "analysis"
		}
	}
	for sym, refusal := range lowering {
		id, ok := r.U.methodBySym[sym]
		if !ok || !r.reached[id] {
			continue
		}
		f := "refusal: " + refusal[0]
		if feats[id] == nil {
			feats[id] = map[string]string{}
		}
		feats[id][f] = refusal[1]
		layer[f] = "lowering"
	}
	if len(feats) == 0 {
		return nil
	}
	g := r.graph()
	byFeature := map[string][]MethodID{}
	for m, fs := range feats {
		for f := range fs {
			byFeature[f] = append(byFeature[f], m)
		}
	}
	var out []CensusRow
	for f, ms := range byFeature {
		sort.Slice(ms, func(i, j int) bool { return ms[i] < ms[j] })
		reach := newBitset(len(g.roots))
		best := MethodID(none)
		for _, m := range ms {
			if s := g.scc[m]; s >= 0 {
				reach.or(g.rootsOf[s])
			}
			if g.dist[m] >= 0 && (best == none || g.dist[m] < g.dist[best]) {
				best = m
			}
		}
		row := CensusRow{Feature: f, Layer: layer[f], Members: len(ms), Entries: reach.count()}
		if best == none {
			best = ms[0]
		}
		row.Example = r.U.Methods[best].Sym
		row.Site = feats[best][f]
		row.Trace = g.trace(r, best)
		out = append(out, row)
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.Entries != b.Entries {
			return a.Entries > b.Entries
		}
		if a.Members != b.Members {
			return a.Members > b.Members
		}
		return a.Feature < b.Feature
	})
	return out
}

// callGraph is the reached call graph with what the census needs: strongly connected components, the public
// entries reaching each, and a shortest-path tree from the entries.
type callGraph struct {
	adj     [][]MethodID
	roots   []MethodID
	scc     []int32
	rootsOf []bitset
	dist    []int32
	pred    []MethodID
}

func (r *Result) graph() *callGraph {
	n := len(r.U.Methods)
	g := &callGraph{adj: make([][]MethodID, n), scc: make([]int32, n), dist: make([]int32, n), pred: make([]MethodID, n)}
	for from, set := range r.calls {
		for to := range set {
			if from != to {
				g.adj[from] = append(g.adj[from], to)
			}
		}
	}
	for i := range g.adj {
		sort.Slice(g.adj[i], func(a, b int) bool { return g.adj[i][a] < g.adj[i][b] })
	}
	g.roots = r.entries
	// Tarjan's algorithm, iterative; components come out sinks first
	index := make([]int32, n)
	low := make([]int32, n)
	on := make([]bool, n)
	for i := range index {
		index[i], g.scc[i] = -1, -1
	}
	var stack []MethodID
	var order [][]MethodID
	next := int32(0)
	type frame struct {
		v MethodID
		i int
	}
	for s := 0; s < n; s++ {
		if !r.reached[s] || index[s] >= 0 {
			continue
		}
		frames := []frame{{v: MethodID(s)}}
		index[s], low[s] = next, next
		next++
		stack = append(stack, MethodID(s))
		on[s] = true
		for len(frames) > 0 {
			f := &frames[len(frames)-1]
			if f.i < len(g.adj[f.v]) {
				w := g.adj[f.v][f.i]
				f.i++
				if index[w] < 0 {
					index[w], low[w] = next, next
					next++
					stack = append(stack, w)
					on[w] = true
					frames = append(frames, frame{v: w})
				} else if on[w] && index[w] < low[f.v] {
					low[f.v] = index[w]
				}
				continue
			}
			v := f.v
			frames = frames[:len(frames)-1]
			if len(frames) > 0 {
				if p := frames[len(frames)-1].v; low[v] < low[p] {
					low[p] = low[v]
				}
			}
			if low[v] == index[v] {
				var comp []MethodID
				for {
					w := stack[len(stack)-1]
					stack = stack[:len(stack)-1]
					on[w] = false
					g.scc[w] = int32(len(order))
					comp = append(comp, w)
					if w == v {
						break
					}
				}
				order = append(order, comp)
			}
		}
	}
	g.rootsOf = make([]bitset, len(order))
	for i := range order {
		g.rootsOf[i] = newBitset(len(g.roots))
	}
	for i, root := range g.roots {
		if s := g.scc[root]; s >= 0 {
			g.rootsOf[s].set(i)
		}
	}
	// topological order is the reverse of Tarjan's: each component passes its entries to its successors
	for c := len(order) - 1; c >= 0; c-- {
		for _, v := range order[c] {
			for _, w := range g.adj[v] {
				if s := g.scc[w]; s >= 0 && s != int32(c) {
					g.rootsOf[s].or(g.rootsOf[c])
				}
			}
		}
	}
	// shortest paths from the entries, in symbol order
	for i := range g.dist {
		g.dist[i], g.pred[i] = -1, none
	}
	var queue []MethodID
	for _, root := range g.roots {
		if g.dist[root] < 0 {
			g.dist[root] = 0
			queue = append(queue, root)
		}
	}
	for len(queue) > 0 {
		v := queue[0]
		queue = queue[1:]
		for _, w := range g.adj[v] {
			if g.dist[w] < 0 {
				g.dist[w], g.pred[w] = g.dist[v]+1, v
				queue = append(queue, w)
			}
		}
	}
	return g
}

func (g *callGraph) trace(r *Result, m MethodID) []string {
	var path []string
	for v := m; v != none && len(path) < 64; v = g.pred[v] {
		path = append(path, r.U.Methods[v].Sym)
		if g.dist[v] <= 0 {
			break
		}
	}
	for i, j := 0, len(path)-1; i < j; i, j = i+1, j-1 {
		path[i], path[j] = path[j], path[i]
	}
	return path
}

// ---- the analysis.json artifact (flint.fir-analysis/1) ----

// AnalysisSchema is analysis.json's schema id.
const AnalysisSchema = "flint.fir-analysis/1"

// Universe counts (G0).
type UniverseCounts struct {
	Types         int `json:"types"`
	CorpusTypes   int `json:"corpusTypes"`
	ExternalTypes int `json:"externalTypes"`
	ArrayTypes    int `json:"arrayTypes"`
	LambdaTypes   int `json:"lambdaTypes"`
	Methods       int `json:"methods"`
	Bodies        int `json:"bodies"`
	Fields        int `json:"fields"`
	TemplateFlows int `json:"templateFlows"`
	TemplateEdges int `json:"templateEdges"`
	Invokes       int `json:"invokes"`
}

// Counts are the universe's sizes and its templates'.
func Counts(u *Universe, tmpls []*tmpl) UniverseCounts {
	var c UniverseCounts
	c.Types, c.Methods, c.Fields = len(u.Types), len(u.Methods), len(u.Fields)
	for _, t := range u.Types {
		switch {
		case t.is(tArray):
			c.ArrayTypes++
		case t.is(tExternal):
			c.ExternalTypes++
		case t.is(tLambda):
			c.LambdaTypes++
		default:
			c.CorpusTypes++
		}
	}
	for _, t := range tmpls {
		if t == nil {
			continue
		}
		if u.Methods[t.method].kind == mNormal || u.Methods[t.method].kind == mCtor {
			c.Bodies++
		}
		c.TemplateFlows += len(t.flows)
		c.TemplateEdges += len(t.edges)
		c.Invokes += len(t.invokes)
	}
	return c
}

// Doc is analysis.json.
type Doc struct {
	Schema     string         `json:"schema"`
	Corpus     string         `json:"corpus"` // the corpus digest the facts hold under (I10)
	Mode       string         `json:"mode"`
	K          string         `json:"k"`
	Universe   UniverseCounts `json:"universe"`
	Solver     Stats          `json:"solver"`
	Facts      FactCounts     `json:"facts"`
	Reach      Reach          `json:"reach"`
	Precision  []Precision    `json:"precision"`
	Census     []CensusRow    `json:"census"`
	Edges      []Edge         `json:"moduleEdges"`
	CallGraph  []CallEdges    `json:"callGraph"`
	Saturation []Saturation   `json:"saturation"`
}

// Saturation is how many flows of a declared type saturated or opened.
type Saturation struct {
	Type      string `json:"type"`
	Saturated int    `json:"saturated"`
	Open      int    `json:"open"`
}

// SaturationByType are the declared types with the most saturated or open flows (at most limit).
func (r *Result) SaturationByType(limit int) []Saturation {
	count := map[TypeID]*Saturation{}
	for i := range r.flows {
		fl := &r.flows[i]
		if fl.mode == modeSet || fl.declared == none {
			continue
		}
		s := count[fl.declared]
		if s == nil {
			s = &Saturation{Type: r.U.Types[fl.declared].Sym}
			count[fl.declared] = s
		}
		if fl.mode == modeSat {
			s.Saturated++
		} else {
			s.Open++
		}
	}
	out := make([]Saturation, 0, len(count))
	for _, s := range count {
		out = append(out, *s)
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i].Saturated+out[i].Open, out[j].Saturated+out[j].Open
		if a != b {
			return a > b
		}
		return out[i].Type < out[j].Type
	})
	if len(out) > limit {
		out = out[:limit]
	}
	return out
}

// Marshal writes analysis.json in canonical form (compiler-ir.md 1.5's rules: keys sorted, defaults omitted, integers
// only), with each element of a list on its own line.
func (d *Doc) Marshal() ([]byte, error) {
	one := func(v any) ([]byte, error) {
		e, err := ir.Marshal(v)
		return bytes.TrimSuffix(e, []byte("\n")), err
	}
	fields := map[string][]byte{}
	var err error
	put := func(key string, v any) {
		if err != nil {
			return
		}
		var e []byte
		e, err = one(v)
		if string(e) != `""` && string(e) != "{}" {
			fields[key] = e
		}
	}
	list := func(key string, n int, at func(int) any) {
		if n == 0 || err != nil {
			return
		}
		var b bytes.Buffer
		b.WriteString("[\n")
		for i := 0; i < n; i++ {
			if i > 0 {
				b.WriteString(",\n")
			}
			var e []byte
			if e, err = one(at(i)); err != nil {
				return
			}
			b.Write(e)
		}
		b.WriteString("\n]")
		fields[key] = b.Bytes()
	}
	put("schema", d.Schema)
	put("corpus", d.Corpus)
	put("mode", d.Mode)
	put("k", d.K)
	put("universe", &d.Universe)
	put("solver", &d.Solver)
	put("facts", &d.Facts)
	reach := d.Reach
	reach.Unreachable = nil
	put("reach", &reach)
	list("callGraph", len(d.CallGraph), func(i int) any { return &d.CallGraph[i] })
	list("census", len(d.Census), func(i int) any { return &d.Census[i] })
	list("moduleEdges", len(d.Edges), func(i int) any { return &d.Edges[i] })
	list("precision", len(d.Precision), func(i int) any { return &d.Precision[i] })
	list("saturation", len(d.Saturation), func(i int) any { return &d.Saturation[i] })
	list("unreachable", len(d.Reach.Unreachable), func(i int) any { return d.Reach.Unreachable[i] })
	if err != nil {
		return nil, err
	}
	keys := make([]string, 0, len(fields))
	for k := range fields {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b bytes.Buffer
	b.WriteByte('{')
	for i, k := range keys {
		if i > 0 {
			b.WriteString(",\n")
		}
		fmt.Fprintf(&b, "%q:", k)
		b.Write(fields[k])
	}
	b.WriteString("}\n")
	return b.Bytes(), nil
}
