// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// The whole-library census (ADR-038), schema flint.compile-library-census/1: what the compiler declared and refused,
// which bodies it compiled and which are stubs (by refusal form), the modules and DUB packages it printed, and the
// engine work queue (JDK internals the bodies need with no binding row, by bodies blocked). The build, oracle and size
// sections are filled by tools/compile_library.py from the same tree, so every later run is comparable key by key.

// LibraryCensusSchema is the census schema id.
const LibraryCensusSchema = "flint.compile-library-census/1"

// LibraryCensus is the census.
type LibraryCensus struct {
	Schema   string        `json:"schema"`
	Upstream string        `json:"upstream"`
	Prefix   string        `json:"prefix"`
	Corpus   CensusCorpus  `json:"corpus"`
	Types    CensusTypes   `json:"types"`
	Members  CensusMembers `json:"members"`
	Bodies   CensusBodies  `json:"bodies"`
	Modules  CensusModules `json:"modules"`
	// BuildInit is build-time class initialization's section (library_bti.go), when it ran.
	BuildInit *BTIReport `json:"buildInit,omitempty"`
	// ClassInit is run-time class initialization's section (CL75, library_clinit.go).
	ClassInit *ClassInitReport `json:"classInit,omitempty"`
	// RootOverrides are CL81's overrides of JavaThrowable's attributed members that miss an attribute
	RootOverrides *RootOverridesReport `json:"rootOverrides,omitempty"`
	// Analysis are the pre-emit analysis's findings by rule (library_analysis.go).
	Analysis []*AnalysisFinding `json:"analysis"`
	// EngineQueue are the JDK internals compiled bodies call with no binding row, by bodies blocked (any refusal in
	// the body, not only its first); Scope the types outside the compiled library they name.
	EngineQueue  []QueueItem `json:"engineQueue"`
	BindingWaits []QueueItem `json:"bindingWaits,omitempty"`
	Scope        []QueueItem `json:"scope"`
	// Build, Oracle and Sizes are tools/compile_library.py's.
	Build  json.RawMessage `json:"build,omitempty"`
	Oracle json.RawMessage `json:"oracle,omitempty"`
	Sizes  json.RawMessage `json:"sizes,omitempty"`

	l        *library
	stubList []StubEntry
	engine   map[string]map[string]bool
	waits    map[string]map[string]bool
	scope    map[string]map[string]bool
	modules  []*LibraryModule
	pkgs     []*LibraryPackage
	perType  map[string]*[2]int // top-level type -> compiled, stubbed
	// synthesized counts the functions the analysis added (CL13, CL15)
	synthesized int
}

// CensusCorpus is the corpus the run read.
type CensusCorpus struct {
	JTree   string   `json:"jtree"`
	Units   int      `json:"units"`
	Unclean []string `json:"unclean,omitempty"`
}

// CensusTypes counts types.
type CensusTypes struct {
	Corpus        int               `json:"corpus"` // top-level and member types of the corpus
	Emitted       int               `json:"emitted"`
	Refused       int               `json:"refused"`
	RefusedBy     map[string]int    `json:"refusedBy"`
	RefusedTypes  map[string]string `json:"refusedTypes"`
	Manifest      int               `json:"manifest"`         // the pinned API's types (the manifest)
	ManifestIn    int               `json:"manifestInCorpus"` // of those, in the corpus
	ManifestOut   []string          `json:"manifestNotInCorpus,omitempty"`
	ManifestEmit  int               `json:"manifestEmitted"`
	NonManifest   int               `json:"nonManifestEmitted"` // package-private and private types emitted
	PrintFailures map[string]string `json:"printFailures,omitempty"`
}

// CensusMembers counts declarations.
type CensusMembers struct {
	Fields       int            `json:"fields"`
	Methods      int            `json:"methods"`
	Constructors int            `json:"constructors"`
	Pending      int            `json:"pending"`
	PendingBy    map[string]int `json:"pendingBy"`
}

// CensusBodies counts bodies.
type CensusBodies struct {
	Total           int            `json:"total"`
	Compiled        int            `json:"compiled"`
	Stubbed         int            `json:"stubbed"`
	StubbedBy       map[string]int `json:"stubbedBy"`      // first refusal form [slice rule]
	StubbedBySlice  map[string]int `json:"stubbedBySlice"` // the slice that owns it
	PendingFields   int            `json:"pendingFieldInitializers"`
	InitializerFail int            `json:"refusedInitializers"`
}

// CensusModules counts the printed tree.
type CensusModules struct {
	Modules   int               `json:"modules"`
	Bytes     int               `json:"bytes"`
	Packages  []*LibraryPackage `json:"packages"`
	Conflicts int               `json:"importConflicts"`
	List      []*LibraryModule  `json:"list"`
}

// QueueItem is one engine-queue or scope entry.
type QueueItem struct {
	Element string   `json:"element"`
	Bodies  int      `json:"bodies"`
	Sample  []string `json:"sample,omitempty"`
}

// StubEntry is one stubbed body (stubs.json).
type StubEntry struct {
	Element string `json:"element"`
	Why     string `json:"why"`
}

func newCensus(l *library) *LibraryCensus {
	c := &LibraryCensus{Schema: LibraryCensusSchema, Prefix: l.opts.Prefix, l: l,
		engine: map[string]map[string]bool{}, waits: map[string]map[string]bool{}, scope: map[string]map[string]bool{},
		perType: map[string]*[2]int{}}
	c.Bodies.StubbedBy, c.Bodies.StubbedBySlice = map[string]int{}, map[string]int{}
	c.Types.RefusedBy, c.Types.RefusedTypes = map[string]int{}, map[string]string{}
	c.Members.PendingBy = map[string]int{}
	c.Types.PrintFailures = map[string]string{}
	c.Corpus.JTree, c.Corpus.Units, c.Corpus.Unclean = filepath.Base(l.opts.JTree), len(l.base.Corpus.Units),
		l.unclean
	return c
}

// topOf is a type node's top-level type ID.
func topOf(t *ir.Node) string {
	id := strings.TrimPrefix(t.Sym, "T:")
	if i := strings.Index(id, "$"); i >= 0 {
		id = id[:i]
	}
	return libCanonical(id)
}

func (c *LibraryCensus) count(t *ir.Node, i int) {
	k := topOf(t)
	if c.perType[k] == nil {
		c.perType[k] = &[2]int{}
	}
	c.perType[k][i]++
}

func (c *LibraryCensus) compiled(t, m *ir.Node) { c.Bodies.Total++; c.Bodies.Compiled++; c.count(t, 0) }

// uncompiled takes back a compiled body the printer then stubbed.
func (c *LibraryCensus) uncompiled(t, m *ir.Node) {
	c.Bodies.Total--
	c.Bodies.Compiled--
	c.perType[topOf(t)][0]--
}

// formKey is a refusal text's form: what precedes its detail.
func formKey(why string) string {
	if i := strings.Index(why, "]"); i >= 0 {
		return why[:i+1]
	}
	if i := strings.Index(why, ": "); i >= 0 {
		return why[:i]
	}
	return why
}

func sliceOf(why string) string {
	i, j := strings.Index(why, "["), strings.Index(why, "]")
	if i < 0 || j < i {
		return "other"
	}
	s := strings.Fields(why[i+1 : j])
	if len(s) == 0 {
		return "other"
	}
	return s[0]
}

func (c *LibraryCensus) stubbed(t, m *ir.Node, why string) {
	c.Bodies.Total++
	c.Bodies.Stubbed++
	c.count(t, 1)
	c.Bodies.StubbedBy[formKey(why)]++
	c.Bodies.StubbedBySlice[sliceOf(why)]++
	c.stubList = append(c.stubList, StubEntry{Element: m.Element, Why: why})
	if m.Body == nil {
		return
	}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K != "Refused" {
			return true
		}
		ref := ir.RefusalOf(n)
		switch ref.Form {
		case "JDK internal without an engine binding":
			add(c.engine, ref.Detail, m.Element)
		case "engine binding":
			key := ref.Detail
			if i := strings.Index(key, ": "); i >= 0 {
				key = strings.TrimPrefix(key[:i], "engine binding ")
			}
			add(c.waits, key, m.Element)
		case "type outside the compiled library":
			add(c.scope, ref.Detail, m.Element)
		}
		return false
	})
}

// unstubbed takes back a stub that isn't a body of its own: CL75's class initializer, which the census counts apart.
func (c *LibraryCensus) unstubbed(t, m *ir.Node, why string) {
	c.Bodies.Total--
	c.Bodies.Stubbed--
	c.perType[topOf(t)][1]--
	c.Bodies.StubbedBy[formKey(why)]--
	if c.Bodies.StubbedBy[formKey(why)] == 0 {
		delete(c.Bodies.StubbedBy, formKey(why))
	}
	c.Bodies.StubbedBySlice[sliceOf(why)]--
	if c.Bodies.StubbedBySlice[sliceOf(why)] == 0 {
		delete(c.Bodies.StubbedBySlice, sliceOf(why))
	}
	for i, e := range c.stubList {
		if e.Element == m.Element {
			c.stubList = append(c.stubList[:i], c.stubList[i+1:]...)
			break
		}
	}
}

func add(m map[string]map[string]bool, key, body string) {
	if m[key] == nil {
		m[key] = map[string]bool{}
	}
	m[key][body] = true
}

func (c *LibraryCensus) initializer(t *ir.Node, why string) { c.Bodies.InitializerFail++ }
func (c *LibraryCensus) pendingField(el, why string)        { c.Bodies.PendingFields++ }
func (c *LibraryCensus) printFailed(id, why string)         { c.Types.PrintFailures[id] = why }
func (c *LibraryCensus) printPending(el, why string)        {}

// queue ranks a map of element -> bodies.
func queue(m map[string]map[string]bool) []QueueItem {
	var out []QueueItem
	for el, bodies := range m {
		q := QueueItem{Element: el, Bodies: len(bodies)}
		for _, b := range sortedKeys(bodies) {
			if len(q.Sample) == 3 {
				break
			}
			q.Sample = append(q.Sample, b)
		}
		out = append(out, q)
	}
	sort.Slice(out, func(i, j int) bool {
		return out[i].Bodies > out[j].Bodies || out[i].Bodies == out[j].Bodies && out[i].Element < out[j].Element
	})
	return out
}

// finish counts the declared corpus and the printed tree.
func (c *LibraryCensus) finish(modules []*LibraryModule, pkgs []*LibraryPackage) {
	l := c.l
	c.Upstream = l.opts.Project + "@" + l.pinTag()
	emitted := map[string]bool{}
	printed := map[string]bool{}
	for _, m := range modules {
		printed[m.Java] = true
	}
	for _, id := range l.order {
		lt := l.types[id]
		c.Types.Corpus++
		top := lt
		for top.outer != nil {
			top = top.outer
		}
		n := l.nodeIn(l.final, id)
		why := lt.refused
		if why == "" && (n == nil || n.DKind == "") {
			why = l.final.Declared.Refused[id]
			if why == "" {
				why = "not declared"
			}
		}
		if why == "" && !printed[top.id] {
			why = "print: " + c.Types.PrintFailures[top.id]
		}
		if why != "" {
			c.Types.Refused++
			c.Types.RefusedBy[formOf(why)]++
			c.Types.RefusedTypes[id] = why
			continue
		}
		c.Types.Emitted++
		emitted[id] = true
		for _, m := range n.Members {
			switch {
			case m.K == "Field" && m.Storage != "skipped":
				c.Members.Fields++
			case m.K == "Method" && m.Role == "ctor" && m.Origin != "mandated":
				c.Members.Constructors++
			case m.K == "Method" && m.Origin != "mandated":
				c.Members.Methods++
			case m.K == "Refused" && m.Form != "type":
				c.Members.Pending++
				c.Members.PendingBy[formOf(m.Why)]++
			}
		}
	}
	for id, entry := range l.u.Types {
		if entry.Project != l.opts.Project {
			continue
		}
		c.Types.Manifest++
		if _, ok := l.types[id]; ok {
			c.Types.ManifestIn++
		} else {
			c.Types.ManifestOut = append(c.Types.ManifestOut, id)
		}
		if emitted[id] {
			c.Types.ManifestEmit++
		}
	}
	sort.Strings(c.Types.ManifestOut)
	c.Types.NonManifest = c.Types.Emitted - c.Types.ManifestEmit
	for _, m := range modules {
		if p := c.perType[m.Java]; p != nil {
			m.Compiled, m.Stubbed = p[0], p[1]
		}
		c.Modules.Bytes += m.Bytes
		c.Modules.Conflicts += len(m.Conflict)
	}
	sort.Slice(modules, func(i, j int) bool { return modules[i].Module < modules[j].Module })
	c.Modules.Modules, c.Modules.List, c.Modules.Packages = len(modules), modules, pkgs
	c.EngineQueue, c.BindingWaits, c.Scope = queue(c.engine), queue(c.waits), queue(c.scope)
	c.Analysis = l.analysis.list()
	c.BuildInit = l.bti
}

// top are a count map's largest entries.
func top(m map[string]int, n int) [][2]string {
	type kv struct {
		k string
		v int
	}
	var all []kv
	for k, v := range m {
		all = append(all, kv{k, v})
	}
	sort.Slice(all, func(i, j int) bool { return all[i].v > all[j].v || all[i].v == all[j].v && all[i].k < all[j].k })
	var out [][2]string
	for i, e := range all {
		if i == n {
			break
		}
		out = append(out, [2]string{fmt.Sprint(e.v), e.k})
	}
	return out
}

// write writes the census JSON, stubs.json beside it, and the summary table.
func (c *LibraryCensus) write(path, summary string) error {
	data, err := json.MarshalIndent(c, "", " ")
	if err != nil {
		return err
	}
	if err := writeLibFile(path, string(data)+"\n"); err != nil {
		return err
	}
	sort.Slice(c.stubList, func(i, j int) bool { return c.stubList[i].Element < c.stubList[j].Element })
	stubs, err := json.MarshalIndent(c.stubList, "", " ")
	if err != nil {
		return err
	}
	if err := writeLibFile(filepath.Join(filepath.Dir(path), "stubs.json"), string(stubs)+"\n"); err != nil {
		return err
	}
	return os.WriteFile(summary, []byte(c.Summary()), 0o644)
}

// Summary is the census's table.
func (c *LibraryCensus) Summary() string {
	var b strings.Builder
	row := func(k string, v any) { fmt.Fprintf(&b, "| %s | %v |\n", k, v) }
	b.WriteString("| Census | Value |\n|---|---:|\n")
	row("corpus units (clean / not clean)", fmt.Sprintf("%d / %d", c.Corpus.Units, len(c.Corpus.Unclean)))
	row("types in the corpus", c.Types.Corpus)
	row("types emitted", c.Types.Emitted)
	row("types refused", c.Types.Refused)
	row("manifest types (in corpus / emitted)", fmt.Sprintf("%d (%d / %d)", c.Types.Manifest, c.Types.ManifestIn,
		c.Types.ManifestEmit))
	row("members declared (fields / methods / constructors)", fmt.Sprintf("%d / %d / %d", c.Members.Fields,
		c.Members.Methods, c.Members.Constructors))
	row("members pending", c.Members.Pending)
	row("bodies", c.Bodies.Total)
	row("bodies compiled", c.Bodies.Compiled)
	row("bodies stubbed", c.Bodies.Stubbed)
	row("modules (D source bytes)", fmt.Sprintf("%d (%d)", c.Modules.Modules, c.Modules.Bytes))
	row("DUB packages", len(c.Modules.Packages))
	if len(c.Oracle) > 0 {
		var o LibraryOracle
		if json.Unmarshal(c.Oracle, &o) == nil {
			row("oracle: compiled bodies / verified / failing / noOracle", fmt.Sprintf("%d / %d / %d / %d",
				o.Candidates, o.Verified, o.Failing, o.NoOracle))
			b.WriteString("\n| Oracle noOracle reason | Bodies |\n|---|---:|\n")
			for _, e := range top(o.NoOracleBy, 15) {
				fmt.Fprintf(&b, "| %s | %s |\n", e[1], e[0])
			}
			b.WriteString("\n| Oracle failure | Bodies |\n|---|---:|\n")
			for _, e := range top(o.FailingBy, 15) {
				fmt.Fprintf(&b, "| %s | %s |\n", e[1], e[0])
			}
		}
	}
	b.WriteString("\n| Analysis rule | Findings |\n|---|---:|\n")
	for _, f := range c.Analysis {
		fmt.Fprintf(&b, "| %s %s | %d |\n", f.Rule, f.Title, f.Count)
	}
	b.WriteString("\n| Types refused, by reason | Types |\n|---|---:|\n")
	for _, e := range top(c.Types.RefusedBy, 15) {
		fmt.Fprintf(&b, "| %s | %s |\n", e[1], e[0])
	}
	b.WriteString("\n| Bodies stubbed, by first refusal | Bodies |\n|---|---:|\n")
	for _, e := range top(c.Bodies.StubbedBy, 25) {
		fmt.Fprintf(&b, "| %s | %s |\n", e[1], e[0])
	}
	b.WriteString("\n| Members pending, by reason | Members |\n|---|---:|\n")
	for _, e := range top(c.Members.PendingBy, 15) {
		fmt.Fprintf(&b, "| %s | %s |\n", e[1], e[0])
	}
	b.WriteString("\n| Engine queue (JDK internal, no binding) | Bodies |\n|---|---:|\n")
	for i, q := range c.EngineQueue {
		if i == 25 {
			break
		}
		fmt.Fprintf(&b, "| `%s` | %d |\n", q.Element, q.Bodies)
	}
	b.WriteString("\n| Types outside the compiled library | Bodies |\n|---|---:|\n")
	for i, q := range c.Scope {
		if i == 20 {
			break
		}
		fmt.Fprintf(&b, "| `%s` | %d |\n", q.Element, q.Bodies)
	}
	return b.String()
}

// RootOverridesReport is CL81's census: by element, the attributes an override of JavaThrowable's getMessage,
// getLocalizedMessage or getCause misses, refused (pending) or bridged (nothrow through JavaNothrowEscape).
type RootOverridesReport struct {
	Refused map[string]string `json:"refused,omitempty"`
	Bridged map[string]string `json:"bridged,omitempty"`
}
