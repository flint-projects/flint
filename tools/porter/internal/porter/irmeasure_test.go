// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
	"time"

	"flint/tools/porter/internal/ir"
)

// TestMeasureWholeJDK times the whole-JDK emit's batch passes (Porter.Emit) against the FIR path B8 builds: the same
// batch lowered to stage L (TrivialLower, the measurement bridge), settled with the generated types' D facts read
// from the IR, and printed. It runs only when asked, under the machine's measure_queue hold:
//
//	FLINT_B8_MEASURE=<report.json> FLINT_B8_HELPER=<flint-port-spring> FLINT_B8_CACHE=<api cache> \
//	    go test ./internal/porter -run TestMeasureWholeJDK -timeout 2h
//
// FLINT_B8_SELECTORS (space-separated Java packages) narrows the batch; by default it is every OpenJDK package with
// a deferred or generated type, as the whole-JDK emit offers them.
func TestMeasureWholeJDK(t *testing.T) {
	report := os.Getenv("FLINT_B8_MEASURE")
	if report == "" {
		t.Skip("FLINT_B8_MEASURE is not set")
	}
	root, err := filepath.Abs("../../../..")
	if err != nil {
		t.Fatal(err)
	}
	cache, _ := filepath.EvalSymlinks(os.Getenv("FLINT_B8_CACHE"))
	helper := os.Getenv("FLINT_B8_HELPER")
	u := NewUniverse(root, cache)
	p := &Porter{U: u, Helper: NewHelper(helper), Repo: NewRepo(root)}
	p.Repo.UseLeafImports()
	u.Bodies = NewBodyTranslator(helper)
	u.Bodies.DeclaredKind = func(module string) string {
		places := p.Index()[module]
		if len(places) == 0 {
			return ""
		}
		return p.Repo.Text(places[0].Path)
	}
	selectors := strings.Fields(os.Getenv("FLINT_B8_SELECTORS"))
	if len(selectors) == 0 {
		packages := map[string]bool{}
		for _, j := range DeferredTypes(u) {
			if j.Project == "openjdk" {
				packages[str(u.Types[j.Type].T.Package)] = true
			}
		}
		for _, row := range u.RowOrder {
			if g, ok := u.Rows[row].Generated.(string); ok && strings.HasPrefix(g, "port-skeleton/") {
				if e, ok := u.Types[row]; ok && e.Project == "openjdk" {
					packages[str(e.T.Package)] = true
				}
			}
		}
		selectors = sortedKeys(packages)
	}
	types := EmitTypes(u, selectors)
	scratch := t.TempDir()
	out := map[string]any{"selectors": len(selectors), "typesOffered": len(types)}
	secs := func(d time.Duration) float64 { return float64(d.Milliseconds()) / 1000 }

	// ---- one-time setup, which Emit's first pass would otherwise include: the helper's reading of every source
	// and `dub describe` of every package's import paths (both cached for the run) ----
	start := time.Now()
	setupItems, setupOrder, _ := p.BatchItems(types, p.Index())
	readSources := time.Since(start)
	start = time.Now()
	setupPackages := map[string]bool{}
	for _, typeID := range setupOrder {
		setupPackages[setupItems[typeID].Package] = true
	}
	p.Repo.PrefetchImportPaths(sortedKeys(setupPackages))
	out["setup"] = map[string]any{"readSources": secs(readSources), "importPaths": secs(time.Since(start)),
		"packages": len(setupPackages)}
	out["selectorList"] = selectors

	// ---- Porter.Emit: the batch passes, describe rounds included ----
	p.Describer = NewDescriber(p.Repo, filepath.Join(scratch, "emit"))
	start = time.Now()
	var passLog []map[string]any
	p.Log = func(m string) { passLog = append(passLog, map[string]any{"at": secs(time.Since(start)), "log": m}) }
	result, err := p.Emit(types, filepath.Join(scratch, "emit"), nil, true, 16)
	if err != nil {
		t.Fatal(err)
	}
	out["emit"] = map[string]any{"seconds": secs(time.Since(start)), "passes": passLog,
		"skeletons": len(result.Derived), "modules": len(result.Files), "rejected": len(result.Rejected)}

	// ---- the parts of one pass, each timed alone with a fresh describe cache ----
	byPackage := map[string][]*Item{}
	for _, typeID := range result.Order {
		byPackage[result.Items[typeID].Package] = append(byPackage[result.Items[typeID].Package], result.Items[typeID])
	}
	var groups []packageGroup
	for _, pkg := range sortedKeys(func() map[string]bool {
		m := map[string]bool{}
		for k := range byPackage {
			m[k] = true
		}
		return m
	}()) {
		groups = append(groups, packageGroup{pkg, byPackage[pkg], p.Repo.ImportPaths(pkg)})
	}
	p.Describer = NewDescriber(p.Repo, filepath.Join(scratch, "d0"))
	start = time.Now()
	facts0 := p.baseFacts(groups, Compilers[0], "", "")
	describe0 := time.Since(start)
	overlay := filepath.Join(scratch, "overlay")
	start = time.Now()
	writeOverlay(overlay, result.Files)
	key := overlayKey(result.Files)
	overlayWrite := time.Since(start)
	p.Describer = NewDescriber(p.Repo, filepath.Join(scratch, "d1"))
	start = time.Now()
	facts1 := p.baseFacts(groups, Compilers[0], overlay, key)
	describe1 := time.Since(start)
	start = time.Now()
	derived := map[string]*Derived{}
	for gi, g := range groups {
		for _, item := range g.items {
			if d, err := Derive(item, u, facts1[gi][item.Type], nil, true); err == nil {
				derived[item.Type] = d
			}
		}
	}
	derive := time.Since(start)
	all := make([]*Item, len(result.Order))
	for i, typeID := range result.Order {
		all[i] = result.Items[typeID]
	}
	start = time.Now()
	if _, err := p.Render(all, derived); err != nil {
		t.Fatal(err)
	}
	render := time.Since(start)
	out["emitPass"] = map[string]any{"describeNoOverlay": secs(describe0), "describeWithOverlay": secs(describe1),
		"derive": secs(derive), "render": secs(render), "overlayWrite": secs(overlayWrite), "derived": len(derived)}

	// ---- the FIR path: lower, settle on IR facts, print ----
	described := map[string]DFacts{} // hand-written D, described once (pass 0's probes)
	_ = facts0
	itemSymbols := map[string]string{} // type id -> the row symbol a subclass's facts name it by
	for _, typeID := range result.Order {
		if row := MappedRow(u, typeID); row != nil {
			itemSymbols[typeID] = describedSymbol(u, typeID, row)
		}
	}
	lower := func(typeID string, _ Facts) (*ir.Unit, error) { return p.TrivialLower(result.Items[typeID]) }
	var factsTime time.Duration
	factsOf := func(typeID string, generated *IRFacts) Facts {
		begin := time.Now()
		defer func() { factsTime += time.Since(begin) }()
		item := result.Items[typeID]
		base := ""
		if parent := ParentOf(u, typeID); parent != "" {
			if row := MappedRow(u, parent); row != nil {
				base = describedSymbol(u, parent, row)
			}
		}
		var implemented []string
		for _, name := range JavaInterfaces(item.Class, item.Scope) {
			stripped, _ := StripAnnotations(name)
			if full, err := item.Scope.Resolve(strings.SplitN(stripped, "<", 2)[0]); err == nil {
				if row := MappedRow(u, full); row != nil {
					implemented = append(implemented, describedSymbol(u, full, row))
				}
			}
		}
		return AssembleFacts(base, implemented, func(s string) (DFacts, bool) {
			if f, ok := generated.Facts(s); ok {
				return f, true
			}
			f, ok := described[s]
			return f, ok
		})
	}
	var lowerTime time.Duration
	timedLower := func(typeID string, f Facts) (*ir.Unit, error) {
		begin := time.Now()
		defer func() { lowerTime += time.Since(begin) }()
		return lower(typeID, f)
	}
	start = time.Now()
	aliased := map[*IRFacts]bool{}
	settled, err := Settle(result.Order, timedLower, func(typeID string, generated *IRFacts) Facts {
		if !aliased[generated] {
			begin := time.Now()
			aliased[generated] = true
			for id, sym := range itemSymbols {
				item := result.Items[id]
				if gu, ok := generated.units[item.Module+"."+DName(item.Class.Name)]; ok {
					generated.Alias(plainSymbol(sym), gu)
				}
			}
			factsTime += time.Since(begin)
		}
		return factsOf(typeID, generated)
	}, nil, 16)
	if err != nil {
		t.Fatal(err)
	}
	settle := time.Since(start)
	var units []*ir.Unit
	for _, typeID := range settled.SettledTypes() {
		units = append(units, settled.Units[typeID])
	}
	byModule := map[string][]*ir.Unit{}
	for _, unit := range units {
		byModule[unit.DModule] = append(byModule[unit.DModule], unit)
	}
	pr := &Printer{Root: root}
	start = time.Now()
	printed, bytes, failures := 0, 0, map[string]string{}
	for _, module := range sortedKeys(func() map[string]bool {
		m := map[string]bool{}
		for k := range byModule {
			m[k] = true
		}
		return m
	}()) {
		text, err := pr.ModuleText(byModule[module])
		if err != nil {
			failures[module] = err.Error()
			continue
		}
		printed++
		bytes += len(text)
	}
	print := time.Since(start)
	start = time.Now()
	for _, unit := range units {
		if _, err := pr.DerivedFromIR(unit); err != nil {
			failures[unit.Name] = err.Error()
		}
	}
	derivedIR := time.Since(start)
	start = time.Now()
	firBytes := 0
	for _, unit := range units {
		data, err := ir.Marshal(unit)
		if err != nil {
			t.Fatal(err)
		}
		firBytes += len(data)
	}
	marshal := time.Since(start)
	sort.Strings(selectors)
	out["fir"] = map[string]any{"settleSeconds": secs(settle), "rounds": settled.Rounds, "lowerSeconds": secs(lowerTime),
		"factsSeconds": secs(factsTime), "units": len(units), "rejected": len(settled.Rejected),
		"printSeconds": secs(print), "modules": printed, "printedBytes": bytes, "derivedSeconds": secs(derivedIR),
		"marshalSeconds": secs(marshal), "firBytes": firBytes, "failures": failures}
	data, _ := json.MarshalIndent(out, "", "  ")
	if err := os.WriteFile(report, append(data, '\n'), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Logf("%s", data)
}
