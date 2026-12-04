// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"flint/tools/porter/internal/py"
)

// The mechanical porter's correctness gate (docs/spring/phase2/porter-plan.md), run as
// `flint-porter gate` (tools/gates.py --gate porter):
//
//	(a) determinism: the corpus is ported twice under different locales, time zones and job orders, every
//	    derivation runs twice in opposite orders, and every committed generated region is regenerated at its
//	    recorded request; any difference fails;
//	(b) corpus reproduction: every hand-ported type, accessor, pure-bean class and class or interface skeleton is
//	    derived, spliced into a copy of the hand module and described on DMD and LDC; the owning package's unit
//	    tests run against the spliced tree. A divergence fails unless api/porter-baseline.json lists it, and that
//	    list only shrinks; the reproduced count per shape only grows;
//	(d) generated regions stay generated: each region's digest matches its text outside its `// port:body`
//	    regions, and no body region still holds its placeholder.
//
// It is tools/porter_gate.py in Go, with the same results; the port-spring runs, probes, package tests and shapes
// run concurrently. Probes and passing package tests whose inputs are all unchanged are reused from the result
// cache (gate_cache.go); both port-spring runs always run.

// Gate is one gate run's inputs and shared state.
type Gate struct {
	Flint, Helper, Cache string
	Jobs, TestJobs       int
	Tests                bool
	Repo                 *Repo
	U                    *Universe
	P                    *Porter
	Locator              *Locator
	Log                  func(string)
	// Jtree, when set, is shared by every regeneration (B34 and the signature types javac resolves).
	Jtree *JtreeStore
	// IR is the same corpus for the FIR body passes: a committed region's IR-only bodies regenerate through it, with
	// the pipeline's adoption (--ir-adopt), loaded at the first one.
	IR *LazyIR

	blockedMu   sync.Mutex
	Blocked     map[string]string
	trackedOnce sync.Once
	tracked     []string
	// Results reuses probes and passing test runs whose inputs are unchanged (gate_cache.go); nil runs everything.
	Results    *ResultCache
	testMemoMu sync.Mutex
	testMemo   map[string]*testMemo
}

// GateOptions are `flint-porter gate`'s options (porter_gate.py's).
type GateOptions struct {
	Flint, Helper, Cache, Report, Keep string
	// Jtree is the OpenJDK corpus's typed trees (tools/porter/jtree_corpus.py --cached): committed regions
	// regenerate with --jtree --typed, as the pipeline emits them.
	Jtree                               string
	Jobs, TestJobs                      int
	NoTests, DigestsOnly, WriteBaseline bool
	Seed                                bool
	Only                                []string
	// ResultCache is the probe and test cache's directory (gate_cache.go); NoResultCache runs every probe and test.
	ResultCache   string
	NoResultCache bool
	CacheMaxMB    int
}

func (r *Result) dict() *py.Dict {
	d := py.NewDict().Set("result", r.Result)
	if r.Shape != "" {
		d.Set("shape", r.Shape)
	}
	if r.Kind != "" {
		d.Set("kind", r.Kind)
	}
	if r.Reason != "" || r.Result == "rejected" || r.Result == "unsupported" || r.Result == "pending" {
		d.Set("reason", r.Reason)
	}
	if r.Result == "extra" {
		if r.Hand != nil {
			d.Set("hand", *r.Hand)
		} else {
			d.Set("hand", nil)
		}
	}
	if r.HandAttributes != nil {
		attrs := make([]any, len(*r.HandAttributes))
		for i, a := range *r.HandAttributes {
			attrs[i] = a
		}
		d.Set("handAttributes", attrs)
	}
	if r.Blocked != "" {
		d.Set("blocked", r.Blocked)
	}
	return d
}

func (r *Results) dict() *py.Dict {
	d := py.NewDict()
	for _, k := range r.Keys() {
		d.Set(k, r.Get(k).dict())
	}
	return d
}

// ---- (d) generated regions ----

func (g *Gate) trackedD() []string {
	var out []string
	for _, rel := range g.trackedFiles() {
		if strings.HasSuffix(rel, ".d") {
			out = append(out, rel)
		}
	}
	return out
}

// CheckDigests is porter_gate.check_digests and check_placeholders.
func (g *Gate) CheckDigests() ([]FoundRegion, []string) {
	files := g.trackedD()
	texts := make([]string, len(files))
	parallel(len(files), func(i int) {
		text, err := py.ReadTextReplace(filepath.Join(g.Repo.Root, files[i]))
		if err == nil {
			texts[i] = text
		}
	})
	var found []FoundRegion
	var failures, placeholders []string
	marker, body := strings.TrimSpace(Marker), strings.TrimSpace(Body)
	for i, rel := range files {
		text := texts[i]
		if strings.Contains(text, marker) {
			regions, err := Regions(text)
			if err != nil {
				failures = append(failures, rel+": "+err.Error())
			}
			for _, r := range regions {
				found = append(found, FoundRegion{rel, r.Line, r.Version, r.Upstream, r.Type, r.Body})
				if Sha256(DigestText(r.Body)) != r.Hex {
					failures = append(failures, fmt.Sprintf("%s:%d: generated region for %s was edited outside its "+
						"port:body regions; change the porter rule or the port plan and regenerate", rel, r.Line, r.Type))
				}
			}
		}
		if strings.Contains(text, body) {
			for _, element := range Placeholders(text) {
				placeholders = append(placeholders, rel+": the port:body region of "+element+" still holds its "+
					"placeholder; write the body, or emit with --strip-pending to leave the member out")
			}
		}
	}
	return found, append(failures, placeholders...)
}

// ---- the shapes ----

func (g *Gate) accessorShape(jobs []GateJob, summary, report *py.Dict, scratch string) (*Results, []string) {
	items, results, derived, skipped := g.CompareAccessors(jobs, scratch)
	var failures []string
	again := map[string]*DerivedAccessor{}
	for i := len(items) - 1; i >= 0; i-- {
		if d, err := DeriveAccessor(&items[i].AccessorItem, g.U, nil); err == nil {
			again[items[i].Element] = d
		}
	}
	for _, item := range items {
		first, ok := derived[item.Element]
		if !ok {
			continue
		}
		if a := again[item.Element]; a == nil || a.Text != first.Text || a.Status != first.Status ||
			!sameStrings(a.Rules, first.Rules) {
			failures = append(failures, item.Element+": the accessor derivation differs between two runs")
		}
	}
	s := SummariseAccessors(items, results, skipped)
	t, _ := s.Get("totals")
	totals := t.(*py.Dict)
	get := func(k string) int {
		v, _ := totals.Get(k)
		if v == nil {
			return 0
		}
		return v.(int)
	}
	accepted := get("reproduced") + get("diverged")
	rate := 0.0
	if accepted > 0 {
		rate = roundTo(float64(get("reproduced"))/float64(accepted), 4)
	}
	shapes, _ := summary.Get("shapes")
	shapes.(*py.Dict).Set("r6-accessor", py.NewDict().Set("elements", get("elements")).Set("accepted", accepted).
		Set("reproduced", get("reproduced")).Set("diverged", get("diverged")).Set("rate", rate))
	s.Set("results", results.dict())
	report.Set("accessors", s)
	return results, failures
}

func (g *Gate) beanShape(jobs []GateJob, summary, report *py.Dict, scratch string) (*Results, []string) {
	items, results, derived, skipped := g.CompareBeans(jobs, scratch)
	var failures []string
	for i := len(items) - 1; i >= 0; i-- {
		item := items[i]
		d, ok := derived[item.Type]
		if !ok {
			continue
		}
		again, err := DeriveBean(item, g.U, d.Overloads, d.Members)
		if err != nil || again.Text != d.Text || !sameRows(again.Rows, d.Rows) {
			failures = append(failures, item.Type+": the pure-bean derivation differs between two runs")
		}
	}
	s := SummariseBeans(items, results, skipped)
	t, _ := s.Get("totals")
	totals := t.(*py.Dict)
	get := func(k string) int {
		v, _ := totals.Get(k)
		if v == nil {
			return 0
		}
		return v.(int)
	}
	accepted := get("reproduced") + get("diverged")
	rate := 0.0
	if accepted > 0 {
		rate = roundTo(float64(get("reproduced"))/float64(accepted), 4)
	}
	shapes, _ := summary.Get("shapes")
	shapes.(*py.Dict).Set("bean-class", py.NewDict().Set("classes", get("classes")).Set("accepted", accepted).
		Set("reproduced", get("reproduced")).Set("diverged", get("diverged")).Set("rate", rate))
	s.Set("results", results.dict())
	report.Set("beanTypes", s)
	return results, failures
}

func sameRows(a, b map[string]RowStatus) bool {
	if len(a) != len(b) {
		return false
	}
	for k, v := range a {
		w, ok := b[k]
		if !ok || v.Status != w.Status || !sameStrings(v.Rules, w.Rules) {
			return false
		}
	}
	return true
}

// skeletonEntry is one type's divergent skeleton elements: their count and the first one's reason.
type skeletonEntry struct {
	Elements int
	Reason   string
}

func (g *Gate) skeletonShape(jobs []GateJob, summary, report *py.Dict, scratch string) (map[string]*skeletonEntry, []string) {
	sc := g.CompareSkeletons(jobs, scratch)
	var failures []string
	for i := len(sc.Items) - 1; i >= 0; i-- {
		item := sc.Items[i]
		d, ok := sc.Derived[item.Type]
		if !ok {
			continue
		}
		again, err := Derive(item.Item, g.U, sc.Facts[item.Type], nil, false)
		if err != nil || again.Text != d.Text || !sameRows(again.Rows, d.Rows) {
			failures = append(failures, item.Type+": the skeleton differs between two runs")
		}
	}
	s := SummariseSkeletons(sc)
	e, _ := s.Get("elements")
	counts := e.(*py.Dict)
	get := func(d *py.Dict, k string) int {
		v, _ := d.Get(k)
		if v == nil {
			return 0
		}
		return v.(int)
	}
	ty, _ := s.Get("types")
	declared := get(counts, "reproduced") + get(counts, "diverged")
	rate := 0.0
	if declared > 0 {
		rate = roundTo(float64(get(counts, "reproduced"))/float64(declared), 4)
	}
	shapes, _ := summary.Get("shapes")
	shapes.(*py.Dict).Set("skeleton", py.NewDict().Set("types", len(sc.Items)).
		Set("typesReproduced", get(ty.(*py.Dict), "reproduced")).Set("declared", declared).
		Set("reproduced", get(counts, "reproduced")).Set("diverged", get(counts, "diverged")).
		Set("pending", get(counts, "pending")).Set("rate", rate))
	s.Set("results", py.NewDict().Set("types", sc.Types.dict()).Set("elements", sc.Elements.dict()))
	report.Set("skeletons", s)
	byType := map[string]*skeletonEntry{}
	for _, element := range sc.Elements.Keys() {
		r := sc.Elements.Get(element)
		if r.Result != "diverged" {
			continue
		}
		typeID, _, _ := strings.Cut(element, "#")
		entry := byType[typeID]
		if entry == nil {
			entry = &skeletonEntry{Reason: element + ": " + r.Kind + ": " + py.Head(r.Reason, 200)}
			byType[typeID] = entry
		}
		entry.Elements++
	}
	return byType, failures
}

func (g *Gate) configurationProperties(summary, report *py.Dict) []string {
	c := &ConfigProps{Root: g.Repo.Root, Helper: g.Helper, Cache: g.Cache}
	hand := c.HandSpec()
	var first, second *py.Dict
	var yield *py.Dict
	parallel(3, func(i int) {
		switch i {
		case 0:
			first = c.Compare(hand, false)
		case 1:
			second = c.Compare(hand, true)
		case 2:
			yield = c.Yield()
		}
	})
	var failures []string
	if py.Dumps(first, -1, true, false) != py.Dumps(second, -1, true, false) {
		failures = append(failures, "configuration properties: the derivation differs between two runs")
	}
	t, _ := first.Get("totals")
	totals := t.(*py.Dict)
	get := func(k string) int { v, _ := totals.Get(k); return v.(int) }
	hand2 := get("fields") + get("unsupported") + get("handOnly")
	rate := 0.0
	if hand2 > 0 {
		rate = roundTo(float64(get("exact"))/float64(hand2), 4)
	}
	shapes, _ := summary.Get("shapes")
	shapes.(*py.Dict).Set("configuration-properties-field", py.NewDict().Set("accepted", hand2).
		Set("reproduced", get("exact")).Set("diverged", get("fields")-get("exact")).Set("rate", rate))
	report.Set("configurationProperties", first)
	report.Set("configurationPropertiesYield", yield)
	return failures
}

// ---- the baseline ----

// decodeOrdered decodes JSON into *py.Dict, []any, string, int, float64, bool and nil, keeping key order.
func decodeOrdered(dec *json.Decoder) (any, error) {
	tok, err := dec.Token()
	if err != nil {
		return nil, err
	}
	switch t := tok.(type) {
	case json.Delim:
		if t == '{' {
			d := py.NewDict()
			for dec.More() {
				k, err := dec.Token()
				if err != nil {
					return nil, err
				}
				v, err := decodeOrdered(dec)
				if err != nil {
					return nil, err
				}
				d.Set(k.(string), v)
			}
			_, err := dec.Token()
			return d, err
		}
		var list []any
		for dec.More() {
			v, err := decodeOrdered(dec)
			if err != nil {
				return nil, err
			}
			list = append(list, v)
		}
		_, err := dec.Token()
		if list == nil {
			list = []any{}
		}
		return list, err
	case json.Number:
		if n, err := strconv.Atoi(t.String()); err == nil {
			return n, nil
		}
		f, err := t.Float64()
		return f, err
	default:
		return t, nil
	}
}

// LoadOrdered reads a JSON file keeping key order.
func LoadOrdered(path string) (*py.Dict, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	v, err := decodeOrdered(dec)
	if err != nil {
		return nil, err
	}
	d, ok := v.(*py.Dict)
	if !ok {
		return nil, fmt.Errorf("%s: not a JSON object", path)
	}
	return d, nil
}

func dictOf(d *py.Dict, key string) *py.Dict {
	if d == nil {
		return nil
	}
	v, ok := d.Get(key)
	if !ok {
		return nil
	}
	out, _ := v.(*py.Dict)
	return out
}

func dictString(d *py.Dict, key string) string {
	v, _ := d.Get(key)
	s, _ := v.(string)
	return s
}

func dictInt(d *py.Dict, key string) int {
	if d == nil {
		return 0
	}
	v, _ := d.Get(key)
	n, _ := v.(int)
	return n
}

func has2(d *py.Dict, key string) bool {
	if d == nil {
		return false
	}
	_, ok := d.Get(key)
	return ok
}

// CompareBaseline is porter_gate.compare_baseline for the type rows, blocked packages and floors.
func (g *Gate) CompareBaseline(baseline *py.Dict, results *Results, summary *py.Dict) []string {
	var failures []string
	listed := dictOf(baseline, "divergences")
	for _, typeID := range results.Keys() {
		r := results.Get(typeID)
		if r.Result == "diverged" && !has2(listed, typeID) {
			failures = append(failures, fmt.Sprintf("%s: new %s divergence (%s): %s", typeID, r.Kind, r.Shape,
				py.Head(r.Reason, 300)))
		}
	}
	if listed != nil {
		keys := append([]string(nil), listed.Keys()...)
		sort.Strings(keys)
		for _, typeID := range keys {
			if r := results.Get(typeID); r != nil && r.Result != "diverged" {
				failures = append(failures, fmt.Sprintf("%s: listed in api/porter-baseline.json but now %s; remove it "+
					"(the list only shrinks)", typeID, r.Result))
			}
		}
	}
	known := dictOf(baseline, "blocked")
	blocked := g.blockedKeys()
	for _, key := range blocked {
		if !has2(known, key) {
			failures = append(failures, fmt.Sprintf("%s unit tests fail without any splice (%s); fix them, or list the "+
				"package in api/porter-baseline.json \"blocked\" with the reason", key, g.Blocked[key]))
		}
	}
	if known != nil {
		keys := append([]string(nil), known.Keys()...)
		sort.Strings(keys)
		for _, key := range keys {
			if _, ok := g.Blocked[key]; !ok {
				failures = append(failures, key+" is listed as blocked but its tests now run; remove it (the list only shrinks)")
			}
		}
	}
	floors := dictOf(baseline, "reproduced")
	shapes := dictOf(summary, "shapes")
	if floors != nil {
		keys := append([]string(nil), floors.Keys()...)
		sort.Strings(keys)
		for _, shape := range keys {
			count := dictInt(dictOf(shapes, shape), "reproduced")
			if floor := dictInt(floors, shape); count < floor {
				failures = append(failures, fmt.Sprintf("%s: %d reproduced, below the baseline floor of %d", shape, count, floor))
			}
		}
	}
	return failures
}

func (g *Gate) blockedKeys() []string {
	keys := make([]string, 0, len(g.Blocked))
	for k := range g.Blocked {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

// CompareElements is porter_gate.compare_accessors: per-element divergences against a shrink-only list.
func CompareElements(baseline *py.Dict, results *Results, key, what string) []string {
	var failures []string
	listed := dictOf(baseline, key)
	for _, element := range results.Keys() {
		r := results.Get(element)
		if r.Result == "diverged" && !has2(listed, element) {
			failures = append(failures, fmt.Sprintf("%s: new %s %s divergence: %s", element, r.Kind, what, py.Head(r.Reason, 300)))
		}
	}
	if listed != nil {
		keys := append([]string(nil), listed.Keys()...)
		sort.Strings(keys)
		for _, element := range keys {
			if r := results.Get(element); r != nil && r.Result != "diverged" {
				failures = append(failures, fmt.Sprintf("%s: listed under %s but now %s; remove it (the list only shrinks)",
					element, key, r.Result))
			}
		}
	}
	return failures
}

// CompareSkeletonCounts is porter_gate.compare_skeletons.
func CompareSkeletonCounts(baseline *py.Dict, byType map[string]*skeletonEntry) []string {
	var failures []string
	listed := dictOf(baseline, "skeletonDivergences")
	types := make([]string, 0, len(byType))
	for t := range byType {
		types = append(types, t)
	}
	sort.Strings(types)
	for _, typeID := range types {
		entry := byType[typeID]
		allowed := dictInt(dictOf(listed, typeID), "elements")
		if entry.Elements > allowed {
			failures = append(failures, fmt.Sprintf("%s: %d divergent skeleton elements, %d listed; first %s", typeID,
				entry.Elements, allowed, entry.Reason))
		}
	}
	if listed != nil {
		keys := append([]string(nil), listed.Keys()...)
		sort.Strings(keys)
		for _, typeID := range keys {
			have := 0
			if e := byType[typeID]; e != nil {
				have = e.Elements
			}
			if have < dictInt(dictOf(listed, typeID), "elements") {
				failures = append(failures, typeID+": fewer divergent skeleton elements than listed; lower the count "+
					"with --write-baseline (the list only shrinks)")
			}
		}
	}
	return failures
}

func perElement(baseline *py.Dict, key string, results *Results, seed bool) *py.Dict {
	known := dictOf(baseline, key)
	out := py.NewDict()
	if results == nil {
		return out
	}
	for _, element := range results.Keys() {
		r := results.Get(element)
		if r.Result != "diverged" {
			continue
		}
		// A list's first baseline seeds itself; after that a new divergence is refused like any other.
		if known != nil && !has2(known, element) && !seed {
			panic(&EnvironmentProblem{element + " is a new " + key + " entry; fix the rule or the port plan"})
		}
		if e := dictOf(known, element); e != nil {
			out.Set(element, e)
		} else {
			out.Set(element, py.NewDict().Set("kind", r.Kind).Set("reason", "triage: "+py.Head(r.Reason, 300)))
		}
	}
	return out
}

func skeletonDivergences(baseline *py.Dict, byType map[string]*skeletonEntry, seed bool) *py.Dict {
	known := dictOf(baseline, "skeletonDivergences")
	out := py.NewDict()
	types := make([]string, 0, len(byType))
	for t := range byType {
		types = append(types, t)
	}
	sort.Strings(types)
	for _, typeID := range types {
		entry := byType[typeID]
		allowed := dictInt(dictOf(known, typeID), "elements")
		if known != nil && entry.Elements > allowed && !seed {
			panic(&EnvironmentProblem{fmt.Sprintf("%s has %d divergent skeleton elements, %d listed; fix the rule or "+
				"the port plan", typeID, entry.Elements, allowed)})
		}
		reason := "triage: " + entry.Reason
		if previous := dictOf(known, typeID); previous != nil {
			reason = dictString(previous, "reason")
		}
		out.Set(typeID, py.NewDict().Set("elements", entry.Elements).Set("reason", reason))
	}
	return out
}

// WriteBaseline is porter_gate.write_baseline: fixed divergences dropped, floors raised; a new divergence is
// refused unless seed.
func (g *Gate) WriteBaseline(path string, baseline *py.Dict, results *Results, summary *py.Dict, seed bool,
	accessorResults, beanResults *Results, skeletonTypes map[string]*skeletonEntry, regenHit map[string]bool) {
	listed := dictOf(baseline, "divergences")
	divergences := py.NewDict()
	for _, typeID := range results.Keys() {
		r := results.Get(typeID)
		if r.Result != "diverged" {
			continue
		}
		if !has2(listed, typeID) && !seed {
			panic(&EnvironmentProblem{typeID + " is a new divergence; fix it, or seed the first baseline with --seed"})
		}
		if e := dictOf(listed, typeID); e != nil {
			divergences.Set(typeID, e)
		} else {
			divergences.Set(typeID, py.NewDict().Set("kind", r.Kind).Set("reason", "triage: "+py.Head(r.Reason, 300)))
		}
	}
	known := dictOf(baseline, "blocked")
	blocked := py.NewDict()
	for _, key := range g.blockedKeys() {
		if !has2(known, key) && !seed {
			panic(&EnvironmentProblem{key + " is newly blocked; fix its tests, or seed the first baseline with --seed"})
		}
		if has2(known, key) {
			blocked.Set(key, dictString(known, key))
		} else {
			blocked.Set(key, "triage: "+g.Blocked[key])
		}
	}
	floors := map[string]int{}
	if f := dictOf(baseline, "reproduced"); f != nil {
		for _, k := range f.Keys() {
			floors[k] = dictInt(f, k)
		}
	}
	shapes := dictOf(summary, "shapes")
	for _, shape := range shapes.Keys() {
		if n := dictInt(dictOf(shapes, shape), "reproduced"); n > floors[shape] {
			floors[shape] = n
		}
	}
	floorKeys := make([]string, 0, len(floors))
	for k := range floors {
		floorKeys = append(floorKeys, k)
	}
	sort.Strings(floorKeys)
	reproduced := py.NewDict()
	for _, k := range floorKeys {
		reproduced.Set(k, floors[k])
	}
	document := py.NewDict().Set("schema", "flint.porter-baseline/1").
		Set("about", "Shrink-only list of accepted-but-divergent porter outputs, and the reproduced count per shape, "+
			"which only grows. tools/porter_gate.py; docs/spring/phase2/porter-plan.md.").
		Set("reproduced", reproduced).Set("blocked", blocked).Set("divergences", divergences).
		Set("accessorDivergences", perElement(baseline, "accessorDivergences", accessorResults, seed)).
		Set("beanDivergences", perElement(baseline, "beanDivergences", beanResults, seed)).
		Set("skeletonDivergences", skeletonDivergences(baseline, skeletonTypes, seed))
	if listed := dictOf(baseline, "regenerationBlocked"); listed != nil {
		kept := py.NewDict()
		for _, k := range listed.Keys() {
			if regenHit[k] {
				v, _ := listed.Get(k)
				kept.Set(k, v)
			}
		}
		if kept.Len() > 0 {
			document.Set("regenerationBlocked", kept)
		}
	}
	if err := os.WriteFile(path, []byte(py.Dumps(document, 1, false, false)+"\n"), 0o644); err != nil {
		panic(err)
	}
}

// ---- the run ----

func (g *Gate) checkTools() {
	for _, t := range [][2]string{{"flint", g.Flint}, {"the port-spring helper", g.Helper}} {
		if !isFile(t[1]) {
			panic(&EnvironmentProblem{fmt.Sprintf("%s is missing at %s; see tools/port-spring/README.md", t[0], t[1])})
		}
	}
	if st, err := os.Stat(g.Cache); err != nil || !st.IsDir() {
		panic(&EnvironmentProblem{fmt.Sprintf("the pinned source cache %s is missing; run flint api fetch --cache %s",
			g.Cache, g.Cache)})
	}
	for _, c := range append(append([]string(nil), Compilers...), "dub") {
		if _, err := exec.LookPath(c); err != nil {
			panic(&EnvironmentProblem{c + " is not on PATH"})
		}
	}
}

func (g *Gate) timed(what string, start time.Time) {
	if g.Log != nil {
		g.Log(fmt.Sprintf("porter gate: %s in %.1fs", what, time.Since(start).Seconds()))
	}
}

// Run is porter_gate.gate: the report and the failures.
func (g *Gate) Run(opts GateOptions, scratch string) (*py.Dict, []string) {
	start := time.Now()
	found, failures := g.CheckDigests()
	report := py.NewDict().Set("regions", len(found))
	if opts.DigestsOnly {
		return report, failures
	}
	g.checkTools()
	var only map[string]bool
	if len(opts.Only) > 0 {
		only = map[string]bool{}
		for _, t := range opts.Only {
			only[t] = true
		}
	}
	// Compiled packages (ADR-038, C4): their regions and types are tools/jdk_cutover.py check's, not emit mode's.
	compiled, err := LoadCompiledPackages(g.Repo.Root)
	if err != nil {
		panic(&EnvironmentProblem{err.Error()})
	}
	found, compiledRegions, compiledFailures := compiled.SplitRegions(found)
	failures = append(failures, compiledFailures...)
	report.Set("compiledRegions", compiledRegions)
	jobs := compiled.DropJobs(GateCorpus(g.U, only))
	if len(jobs) == 0 {
		panic(&EnvironmentProblem{"the corpus is empty"})
	}
	whole := compiled.DropJobs(GateCorpus(g.U, nil))
	// dub describe runs one at a time (DUB shares state on disk); every later step reads its cache.
	pkgSet := map[string]bool{}
	index := g.P.Index()
	for _, job := range whole {
		for _, place := range index[job.Module] {
			if p := g.Repo.PackageOf(place.Path); p != "" {
				pkgSet[p] = true
			}
		}
	}

	var mu sync.Mutex
	// Each step's failures, appended in porter_gate.py's order once all have run.
	var regenFailed []RegenFailure
	var det, regenerated, skeletonRegions, accessorFailures, beanFailures, skeletonFailures, cpFailures []string
	var results, accessorResults, beanResults *Results
	var skeletonTypes map[string]*skeletonEntry
	shapeReports := map[string]*py.Dict{}
	cpReport, cpSummary := py.NewDict(), py.NewDict().Set("shapes", py.NewDict())
	steps := []func(){
		func() { // (a) committed regions regenerated
			t := time.Now()
			modules := map[string]string{}
			for _, module := range index.SortedModules() {
				for _, place := range index[module] {
					modules[place.Path] = module
				}
			}
			for _, job := range whole {
				modules[job.Type] = job.Module
			}
			var plain, skeleton []FoundRegion
			for _, f := range found {
				if strings.HasPrefix(f.Version, "port-skeleton/") {
					skeleton = append(skeleton, f)
				} else {
					plain = append(plain, f)
				}
			}
			parallel(2, func(i int) {
				if i == 0 {
					regenerated = g.Regenerate(plain, modules)
				} else if len(skeleton) > 0 {
					regenFailed = g.RegenerateSkeletons(skeleton, filepath.Join(scratch, "regenerate"))
				}
			})
			g.timed("regenerated regions", t)
		},
		func() {
			t := time.Now()
			cpFailures = g.configurationProperties(cpSummary, cpReport)
			g.timed("configuration properties", t)
		},
		func() {
			t := time.Now()
			r := py.NewDict().Set("shapes", py.NewDict())
			accessorResults, accessorFailures = g.accessorShape(jobs, r, r, filepath.Join(scratch, "accessors"))
			mu.Lock()
			shapeReports["accessors"] = r
			mu.Unlock()
			g.timed("accessor shape", t)
		},
		func() {
			t := time.Now()
			r := py.NewDict().Set("shapes", py.NewDict())
			beanResults, beanFailures = g.beanShape(jobs, r, r, filepath.Join(scratch, "beans"))
			mu.Lock()
			shapeReports["beans"] = r
			mu.Unlock()
			g.timed("pure-bean shape", t)
		},
		func() {
			t := time.Now()
			r := py.NewDict().Set("shapes", py.NewDict())
			skeletonTypes, skeletonFailures = g.skeletonShape(jobs, r, r, filepath.Join(scratch, "skeletons"))
			mu.Lock()
			shapeReports["skeletons"] = r
			mu.Unlock()
			g.timed("skeleton shape", t)
		},
	}
	// (a) and (b) for port-spring's shapes. The ports need no import paths, so they start before `dub describe`;
	// the second, reversed run under another locale shares their slots, and reproduction needs only the first.
	portsDone := make(chan any, 1)
	go func() {
		defer func() { portsDone <- recover() }()
		t := time.Now()
		first, second := g.PortTwice(jobs, func(first map[string][]byte) {
			g.timed("port-spring runs", t)
			results = g.Reproduce(jobs, first, filepath.Join(scratch, "typerow"))
		})
		det = g.Determinism(jobs, first, second)
		g.timed("port-spring determinism and reproduction", t)
	}()
	func() {
		defer func() {
			if r := recover(); r != nil {
				<-portsDone // the ports stop before the problem ends the run
				panic(r)
			}
		}()
		g.Repo.PrefetchImportPaths(sortedKeys(pkgSet))
		g.timed("corpus and import paths", start)
		parallel(len(steps), func(i int) { steps[i]() })
	}()
	if r := <-portsDone; r != nil {
		panic(r)
	}
	baselinePath := filepath.Join(g.Repo.Root, "api", "porter-baseline.json")
	var baseline *py.Dict
	if isFile(baselinePath) {
		b, err := LoadOrdered(baselinePath)
		if err != nil {
			panic(err)
		}
		baseline = b
	}
	var regenHit map[string]bool
	if len(opts.Only) == 0 {
		skeletonRegions, regenHit = ListedRegenerations(baseline, regenFailed)
	} else {
		for _, f := range regenFailed {
			skeletonRegions = append(skeletonRegions, f.Msg)
		}
	}
	for _, f := range [][]string{det, regenerated, skeletonRegions, accessorFailures, beanFailures, skeletonFailures,
		cpFailures} {
		failures = append(failures, f...)
	}

	// The report in porter_gate.py's order.
	s := Summarise(jobs, results)
	shapes := dictOf(s, "shapes")
	for _, name := range []string{"accessors", "beans", "skeletons"} {
		r := shapeReports[name]
		for _, k := range dictOf(r, "shapes").Keys() {
			v, _ := dictOf(r, "shapes").Get(k)
			shapes.Set(k, v)
		}
	}
	for _, k := range dictOf(cpSummary, "shapes").Keys() {
		v, _ := dictOf(cpSummary, "shapes").Get(k)
		shapes.Set(k, v)
	}
	blocked := py.NewDict()
	for _, k := range g.blockedKeys() {
		blocked.Set(k, g.Blocked[k])
	}
	report.Set("blocked", blocked)
	for _, name := range []string{"accessors", "beans", "skeletons"} {
		key := map[string]string{"accessors": "accessors", "beans": "beanTypes", "skeletons": "skeletons"}[name]
		if v, ok := shapeReports[name].Get(key); ok {
			report.Set(key, v)
		}
	}
	for _, k := range cpReport.Keys() {
		v, _ := cpReport.Get(k)
		report.Set(k, v)
	}
	for _, k := range s.Keys() {
		v, _ := s.Get(k)
		report.Set(k, v)
	}
	report.Set("tests", g.Tests)
	if opts.WriteBaseline {
		if len(opts.Only) > 0 || !g.Tests {
			panic(&EnvironmentProblem{"--write-baseline needs the whole corpus with tests"})
		}
		if baseline == nil {
			baseline = py.NewDict()
		}
		g.WriteBaseline(baselinePath, baseline, results, s, opts.Seed, accessorResults, beanResults, skeletonTypes,
			regenHit)
		b, err := LoadOrdered(baselinePath)
		if err != nil {
			panic(err)
		}
		baseline = b
	}
	if baseline == nil {
		failures = append(failures, "api/porter-baseline.json is missing; seed it with --write-baseline --seed")
	} else if len(opts.Only) == 0 {
		failures = append(failures, g.CompareBaseline(baseline, results, s)...)
		failures = append(failures, CompareElements(baseline, accessorResults, "accessorDivergences", "accessor")...)
		failures = append(failures, CompareElements(baseline, beanResults, "beanDivergences", "pure-bean")...)
		failures = append(failures, CompareSkeletonCounts(baseline, skeletonTypes)...)
	} else {
		// --only: the baseline entries of the named types only (development; never a gate pass).
		failures = append(failures, onlyFailures(only, g.CompareBaseline(baseline, results, s),
			CompareElements(baseline, accessorResults, "accessorDivergences", "accessor"),
			CompareElements(baseline, beanResults, "beanDivergences", "pure-bean"),
			CompareSkeletonCounts(baseline, skeletonTypes))...)
	}
	report.Set("results", results.dict())
	g.timed("whole gate", start)
	return report, failures
}

// onlyFailures keeps the failures that name one of the types.
func onlyFailures(only map[string]bool, lists ...[]string) []string {
	var out []string
	for _, list := range lists {
		for _, f := range list {
			head, _, _ := strings.Cut(f, ": ")
			typeID, _, _ := strings.Cut(head, "#")
			if only[typeID] {
				out = append(out, f)
			}
		}
	}
	return out
}

// GateMain runs `flint-porter gate` and returns the exit status: 0 green, 1 failures, 2 a missing input.
func GateMain(args []string, root string, stdout, stderr io.Writer) (status int) {
	opts := GateOptions{
		Flint:       filepath.Join(root, ".flint", "bin", "flint"),
		Helper:      filepath.Join(root, ".flint", "port-spring", "flint-port-spring"),
		Cache:       filepath.Join(root, ".flint", "cache", "api"),
		Report:      filepath.Join(root, "artifacts", "porter", "report.json"),
		Jobs:        8,
		ResultCache: filepath.Join(root, ".flint", "cache", "porter-gate"),
		CacheMaxMB:  512,
	}
	usage := func(msg string) int {
		fmt.Fprintln(stderr, "usage: flint-porter gate [--flint F] [--helper H] [--cache C] [--jobs N] [--test-jobs N] "+
			"[--no-tests] [--only TYPE]... [--digests-only] [--write-baseline [--seed]] [--keep DIR] [--report JSON] "+
			"[--result-cache DIR | --no-result-cache] [--cache-max-mb N] [--jtree DIR]")
		fmt.Fprintln(stderr, "flint-porter gate: error: "+msg)
		return 2
	}
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		takes := map[string]*string{"--flint": &opts.Flint, "--helper": &opts.Helper, "--cache": &opts.Cache,
			"--keep": &opts.Keep, "--report": &opts.Report, "--result-cache": &opts.ResultCache, "--jtree": &opts.Jtree}
		ints := map[string]*int{"--jobs": &opts.Jobs, "--test-jobs": &opts.TestJobs, "--cache-max-mb": &opts.CacheMaxMB}
		if ptr, ok := takes[name]; ok || ints[name] != nil || name == "--only" {
			if !inline {
				if i+1 >= len(args) {
					return usage("argument " + name + ": expected one argument")
				}
				i++
				value = args[i]
			}
			switch {
			case name == "--only":
				opts.Only = append(opts.Only, value)
			case ok:
				*ptr = value
			default:
				n, err := strconv.Atoi(value)
				if err != nil || n < 1 {
					return usage("argument " + name + ": invalid int value: " + value)
				}
				*ints[name] = n
			}
			continue
		}
		switch args[i] {
		case "--no-tests":
			opts.NoTests = true
		case "--digests-only":
			opts.DigestsOnly = true
		case "--write-baseline":
			opts.WriteBaseline = true
		case "--seed":
			opts.Seed = true
		case "--no-result-cache":
			opts.NoResultCache = true
		default:
			return usage("unrecognized arguments: " + args[i])
		}
	}
	if opts.TestJobs == 0 {
		opts.TestJobs = 8
	}
	abs := func(p string) string {
		a, err := filepath.Abs(p)
		if err != nil {
			panic(err)
		}
		if r, err := filepath.EvalSymlinks(a); err == nil {
			return r
		}
		return a
	}
	opts.Flint, opts.Helper, opts.Cache = abs(opts.Flint), abs(opts.Helper), abs(opts.Cache)
	defer func() {
		if r := recover(); r != nil {
			if e, ok := r.(*EnvironmentProblem); ok {
				fmt.Fprintln(stderr, "PORTER GATE ERROR:", e.Msg)
				status = 2
				return
			}
			panic(r)
		}
	}()
	scratch, err := os.MkdirTemp("", "flint-porter-gate-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(scratch)
	repo := NewRepo(root)
	var u *Universe
	if !opts.DigestsOnly {
		u = NewUniverse(root, opts.Cache)
	}
	var cache *ResultCache
	if !opts.NoResultCache {
		cache = NewResultCache(abs(opts.ResultCache), scratch)
		cache.MaxBytes = int64(opts.CacheMaxMB) << 20
	}
	p := &Porter{U: u, Helper: NewHelper(opts.Helper), Repo: repo}
	p.Describer = NewDescriber(repo, filepath.Join(scratch, "describe"))
	p.Describer.Cache = cache
	g := &Gate{Flint: opts.Flint, Helper: opts.Helper, Cache: opts.Cache, Jobs: opts.Jobs, TestJobs: opts.TestJobs,
		Tests: !opts.NoTests, Repo: repo, U: u, P: p,
		Locator: &Locator{Repo: repo, Scratch: filepath.Join(scratch, "locate"), Cache: cache},
		Blocked: map[string]string{}, Log: func(m string) { fmt.Fprintln(stderr, m) }, Results: cache}
	if opts.Jtree != "" {
		g.Jtree = NewJtreeStore(abs(opts.Jtree), abs(opts.Cache))
		g.Jtree.Typed = true
		g.IR = NewLazyIR(root, abs(opts.Jtree))
	}
	report, failures := g.Run(opts, scratch)
	if cache != nil && !opts.DigestsOnly {
		kept, err := cache.Prune()
		msg := fmt.Sprintf("porter gate: result cache %s: %d probes reused, %d run, %d recorded; %d test runs reused, "+
			"%d run; %.1f MiB kept", cache.Dir, cache.Hits.Load(), cache.Misses.Load(), cache.Stores.Load(),
			cache.TestHits.Load(), cache.TestRuns.Load(), float64(kept)/(1<<20))
		if err != nil {
			msg += " (pruning: " + err.Error() + ")"
		}
		g.Log(msg)
	}
	if opts.Keep != "" {
		if err := exec.Command("cp", "-a", scratch+"/.", opts.Keep).Run(); err != nil {
			os.MkdirAll(opts.Keep, 0o755)
			exec.Command("cp", "-a", scratch+"/.", opts.Keep).Run()
		}
	}
	list := make([]any, len(failures))
	for i, f := range failures {
		list[i] = f
	}
	report.Set("failures", list)
	if err := os.MkdirAll(filepath.Dir(opts.Report), 0o755); err != nil {
		panic(err)
	}
	if err := os.WriteFile(opts.Report, []byte(py.Dumps(report, 1, false, false)+"\n"), 0o644); err != nil {
		panic(err)
	}
	brief := py.NewDict()
	for _, k := range report.Keys() {
		switch k {
		case "results", "rejections", "configurationProperties", "accessors", "beanTypes", "skeletons":
			continue
		}
		v, _ := report.Get(k)
		brief.Set(k, v)
	}
	fmt.Fprintln(stdout, py.Dumps(brief, 1, false, false))
	for _, f := range failures {
		fmt.Fprintln(stderr, "PORTER GATE FAILED:", f)
	}
	if len(failures) > 0 || (opts.NoTests && len(opts.Only) == 0 && !opts.DigestsOnly) {
		return 1
	}
	return 0
}

// CompareMain is skeletons.py --compare [--only TYPE]... [--json FILE]: skeleton mode against the hand ports.
func CompareMain(root, helper, cache string, only []string, jsonPath string, stdout, stderr io.Writer) int {
	abs, err := filepath.Abs(cache)
	if err != nil {
		panic(err)
	}
	scratch, err := os.MkdirTemp("", "flint-skeletons-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(scratch)
	repo := NewRepo(root)
	p := &Porter{U: NewUniverse(root, abs), Helper: NewHelper(helper), Repo: repo}
	p.Describer = NewDescriber(repo, filepath.Join(scratch, "describe"))
	g := &Gate{Helper: helper, Cache: abs, Repo: repo, U: p.U, P: p,
		Locator: &Locator{Repo: repo, Scratch: filepath.Join(scratch, "locate")}, Blocked: map[string]string{}}
	var set map[string]bool
	if len(only) > 0 {
		set = map[string]bool{}
		for _, t := range only {
			set[t] = true
		}
	}
	sc := g.CompareSkeletons(GateCorpus(p.U, set), scratch)
	result := SummariseSkeletons(sc)
	types, _ := result.Get("types")
	out := py.NewDict()
	for _, k := range result.Keys() {
		if k != "types" {
			v, _ := result.Get(k)
			out.Set(k, v)
		}
	}
	out.Set("types", types)
	if jsonPath != "" {
		full := py.NewDict()
		for _, k := range out.Keys() {
			v, _ := out.Get(k)
			full.Set(k, v)
		}
		full.Set("results", py.NewDict().Set("types", sc.Types.dict()).Set("elements", sc.Elements.dict()))
		if err := os.MkdirAll(filepath.Dir(jsonPath), 0o755); err != nil {
			panic(err)
		}
		if err := os.WriteFile(jsonPath, []byte(py.Dumps(full, 1, true, false)+"\n"), 0o644); err != nil {
			panic(err)
		}
	}
	fmt.Fprintln(stdout, py.Dumps(out, 1, false, false))
	return 0
}
