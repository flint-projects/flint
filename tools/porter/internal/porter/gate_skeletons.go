// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// Skeleton mode against the hand ports (skeletons.compare): every hand-ported class and interface declared,
// spliced over the hand type and compared per member on DMD and LDC, and its rows compared.

// SkeletonShape is the shape name of a skeleton.
const SkeletonShape = "skeleton"

// SkeletonItem is one corpus class or interface, read.
type SkeletonItem struct {
	*Item
	Job GateJob
}

// SkeletonCompare is skeletons.compare's result.
type SkeletonCompare struct {
	Items    []*SkeletonItem
	Types    *Results
	Elements *Results
	Derived  map[string]*Derived
	Facts    map[string]Facts
	Skipped  *py.Counter
}

// CompareSkeletons is skeletons.compare over the gate's jobs.
func (g *Gate) CompareSkeletons(jobs []GateJob, scratch string) *SkeletonCompare {
	read, readJobs, skipped := g.readAll(jobs, "class", "interface")
	out := &SkeletonCompare{Types: NewResults(), Elements: NewResults(), Derived: map[string]*Derived{},
		Facts: map[string]Facts{}, Skipped: skipped}
	for i, item := range read {
		out.Items = append(out.Items, &SkeletonItem{item, readJobs[i]})
	}
	index := g.P.Index()
	byPackage := map[string][]*SkeletonItem{}
	for _, item := range out.Items {
		var owners []string
		for _, place := range index[item.Job.Module] {
			owners = append(owners, g.Repo.PackageOf(place.Path))
		}
		if len(owners) == 0 || owners[0] == "" {
			out.Types.Set(item.Type, &Result{Result: "rejected", Reason: "no package declares " + item.Job.Module})
			continue
		}
		byPackage[owners[0]] = append(byPackage[owners[0]], item)
	}
	pkgs := make([]string, 0, len(byPackage))
	for p := range byPackage {
		pkgs = append(pkgs, p)
	}
	sort.Strings(pkgs)
	roots := make([][]string, len(pkgs))
	for i, p := range pkgs {
		roots[i] = g.Repo.ImportPaths(p)
	}
	groups := make([]packageGroup, len(pkgs))
	for i, p := range pkgs {
		var items []*Item
		for _, s := range byPackage[p] {
			items = append(items, s.Item)
		}
		groups[i] = packageGroup{pkg: p, items: items, roots: roots[i]}
	}
	facts := g.P.baseFacts(groups, Compilers[0], "", "")
	derivedEach := make([]map[string]*Derived, len(pkgs))
	parallel(len(pkgs), func(i int) {
		derived := map[string]*Derived{}
		var live []*SkeletonItem
		for _, item := range byPackage[pkgs[i]] {
			item.Item.Scope.Unreachable = func(m string) string {
				for _, p := range index[m] {
					if has(roots[i], p.Root) {
						return ""
					}
				}
				if len(index[m]) == 0 {
					return ""
				}
				return g.Repo.PackageOf(index[m][0].Path)
			}
			d, err := Derive(item.Item, g.U, facts[i][item.Type], nil, false)
			if err != nil {
				if AsUnsupported(err) == nil {
					panic(err)
				}
				out.Types.Set(item.Type, &Result{Result: "rejected", Reason: err.Error()})
				continue
			}
			derived[item.Type] = d
			live = append(live, item)
		}
		derivedEach[i] = derived
		g.compareSkeletonPackage(pkgs[i], live, derived, out.Types, out.Elements, roots[i], index,
			filepath.Join(scratch, "overlay", pkgs[i]), filepath.Join(scratch, "overlay-alone", pkgs[i]))
	})
	for i, m := range derivedEach {
		for k, v := range m {
			out.Derived[k] = v
			out.Facts[k] = facts[i][k]
		}
	}
	for _, item := range out.Items {
		d, ok := out.Derived[item.Type]
		if !ok {
			continue
		}
		if r := out.Types.Get(item.Type); r != nil && r.Result == "rejected" {
			continue
		}
		for _, element := range d.pendingOrder {
			out.Elements.Set(element, &Result{Result: "pending", Reason: d.Pending[element]})
		}
		for _, element := range d.RowKeys {
			if element == item.Type || out.Elements.Get(element) == nil {
				continue
			}
			rs := d.Rows[element]
			row := g.U.Row(item.Job.Project, item.Job.Tag, element)
			if row == nil || (row.Status != "ported" && row.Status != "adapted") {
				r := &Result{Result: "extra", HandNone: row == nil}
				if row != nil {
					s := row.Status
					r.Hand = &s
				}
				out.Elements.Set(element, r)
			} else if row.Status != rs.Status || !sameStrings(row.Rules, rs.Rules) {
				out.Elements.Diverge(element, "mapping", fmt.Sprintf("hand %s %s, porter %s %s", row.Status,
					pyList(row.Rules), rs.Status, pyList(rs.Rules)))
			}
		}
		if t := out.Types.Get(item.Type); len(d.Pending) > 0 && t != nil && t.Result == "reproduced" {
			out.Types.Set(item.Type, &Result{Result: "diverged", Kind: "pending",
				Reason: fmt.Sprintf("%d member(s) pending", len(d.Pending))})
		}
	}
	return out
}

// spliceAll is skeletons.splice_all: {place: module text} with every item's skeleton spliced over its hand type.
func (g *Gate) spliceAll(items []*SkeletonItem, places map[string]Place, derived map[string]*Derived) (map[Place]string, []Place, error) {
	texts := map[Place]string{}
	var order []Place
	for _, item := range items {
		place := places[item.Type]
		text, ok := texts[place]
		if !ok {
			text = g.Repo.Text(place.Path)
			order = append(order, place)
		}
		d := derived[item.Type]
		next, err := SpliceOne(text, lastPart(item.Job.Symbol), WithImports(d.Text, text, d.Imports))
		if err != nil {
			return nil, nil, err
		}
		texts[place] = next
	}
	return texts, order, nil
}

func writePlaces(overlay string, texts map[Place]string, order []Place) {
	for _, place := range order {
		rel, err := filepath.Rel(place.Root, place.Path)
		if err != nil {
			panic(err)
		}
		writeText(filepath.Join(overlay, rel), texts[place])
	}
}

// describeEach is skeletons.describe_each: one probe for all, then one per symbol when that fails.
func (g *Gate) describeEach(compiler, overlay, key string, roots, symbols []string) (map[string]string, map[string]string) {
	if found, err := g.P.Describer.Describe(compiler, overlay, key, roots, symbols); err == nil {
		return found, map[string]string{}
	}
	each := make([]map[string]string, len(symbols))
	errs := make([]error, len(symbols))
	parallel(len(symbols), func(i int) {
		each[i], errs[i] = g.P.Describer.Describe(compiler, overlay, key, roots, symbols[i:i+1])
	})
	found, failed := map[string]string{}, map[string]string{}
	for i, s := range symbols {
		if errs[i] != nil {
			message := errs[i].Error()
			if strings.Contains(message, "Stack dump") {
				failed[s] = "compiler crash"
			} else {
				failed[s] = FirstError(message)
			}
			continue
		}
		for k, v := range each[i] {
			found[k] = v
		}
	}
	return found, failed
}

var overloadIndexRe = py.Re(`^(\S+?)#\d+ `)

// APIByName is skeletons.api_by_name: {D member name: sorted lines} of the non-private, non-package API, without
// overload indices.
func APIByName(description string) map[string][]string {
	found := map[string][]string{}
	for _, line := range py.SplitLines(description, false) {
		parts := py.Fields(line)
		if len(parts) > 1 && (parts[1] == "private" || parts[1] == "package") {
			continue
		}
		head := ""
		if len(parts) > 0 {
			head = parts[0]
		}
		member := ""
		if _, rest, ok := strings.Cut(head, "."); ok {
			member, _, _ = strings.Cut(rest, "#")
		}
		found[member] = append(found[member], overloadIndexRe.ReplaceAllString(line, "${1} "))
	}
	for k := range found {
		sort.Strings(found[k])
	}
	return found
}

var (
	attributeWords = []string{"pure", "nothrow", "@nogc", "@safe", "@trusted", "@system", "@live"}
	trailingAttrs  = py.Re(`\)( [\w@ ]*)?$`)
)

// stripAttributeWords is ATTRIBUTE.sub(”, s): ` word` removed wherever a space follows it.
func stripAttributeWords(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); {
		if s[i] == ' ' {
			removed := false
			for _, w := range attributeWords {
				end := i + 1 + len(w)
				if strings.HasPrefix(s[i+1:], w) && end < len(s) && s[end] == ' ' {
					i = end
					removed = true
					break
				}
			}
			if removed {
				continue
			}
		}
		b.WriteByte(s[i])
		i++
	}
	return b.String()
}

// WithoutAttributes is skeletons.without_attributes: the lines without function attributes.
func WithoutAttributes(lines []string) []string {
	out := make([]string, len(lines))
	for i, line := range lines {
		text := py.RStrip(stripAttributeWords(line + " "))
		out[i] = trailingAttrs.ReplaceAllStringFunc(text, func(m string) string {
			kept := ")"
			for _, w := range py.Fields(m[1:]) {
				if w == "virtual" || w == "abstract" || w == "static" || w == "final" {
					kept += " " + w
				}
			}
			return kept
		})
	}
	return out
}

func (g *Gate) compareSkeletonPackage(pkg string, group []*SkeletonItem, derived map[string]*Derived, types,
	elements *Results, roots []string, index Index, overlay, alone string) {
	set := map[string]bool{}
	for _, item := range group {
		set[item.Job.Symbol] = true
	}
	if len(set) == 0 {
		return
	}
	declaring := g.Locator.Locate(roots, sortedKeys(set))
	var fileOrder []Place
	files := map[Place][]*SkeletonItem{}
	for _, item := range group {
		var place *Place
		for _, p := range index[declaring[item.Job.Symbol]] {
			if has(roots, p.Root) {
				p := p
				place = &p
				break
			}
		}
		if place == nil {
			types.Set(item.Type, &Result{Result: "diverged", Kind: "api",
				Reason: "the hand type is not declared in the package's import paths"})
			continue
		}
		d := derived[item.Type]
		modules := map[string]bool{}
		for _, name := range d.Imports.Keys {
			if !tables.DruntimeClass(name) { // druntime's own: no import, so no dependency (as WithImports and emit skip it)
				modules[headPart(d.Imports.M[name])] = true
			}
		}
		var unreachable []string
		for _, m := range sortedKeys(modules) {
			reachable := false
			for _, p := range index[m] {
				reachable = reachable || has(roots, p.Root)
			}
			if !reachable {
				unreachable = append(unreachable, m)
			}
		}
		if len(unreachable) > 0 {
			reason := fmt.Sprintf(":%s has no DUB dependency declaring %s", pkg, strings.Join(unreachable, ", "))
			types.Set(item.Type, &Result{Result: "diverged", Kind: "dependency", Reason: reason})
			for _, element := range d.RowKeys {
				if element != item.Type {
					elements.Set(element, &Result{Result: "diverged", Kind: "dependency", Reason: reason})
				}
			}
			continue
		}
		if _, ok := files[*place]; !ok {
			fileOrder = append(fileOrder, *place)
		}
		files[*place] = append(files[*place], item)
	}
	var live []*SkeletonItem
	places := map[string]Place{}
	for _, place := range fileOrder {
		for _, item := range files[place] {
			if _, _, err := g.spliceAll([]*SkeletonItem{item}, map[string]Place{item.Type: place}, derived); err != nil {
				types.Set(item.Type, &Result{Result: "diverged", Kind: "api", Reason: "cannot splice: " + err.Error()})
				continue
			}
			places[item.Type] = place
			live = append(live, item)
		}
	}
	texts, order, err := g.spliceAll(live, places, derived)
	if err != nil {
		var names []string
		for _, item := range live {
			names = append(names, item.Type)
		}
		panic(fmt.Errorf("splicing %s together: %w", strings.Join(names, ", "), err))
	}
	writePlaces(overlay, texts, order)
	set = map[string]bool{}
	for _, item := range live {
		set[item.Job.Symbol] = true
	}
	wanted := sortedKeys(set)
	if len(wanted) == 0 {
		return
	}
	for _, item := range live {
		types.Set(item.Type, &Result{Result: "reproduced", Shape: SkeletonShape})
		for _, element := range derived[item.Type].RowKeys {
			if element != item.Type {
				elements.Set(element, &Result{Result: "reproduced", Shape: SkeletonShape})
			}
		}
	}
	key := uniqueKey(overlay)
	// Every compiler's probes at once; a compiler whose hand descriptions fail for some type describes the overlay
	// again without them, as Python's sequential loop does.
	type probes struct {
		hand, spliced map[string]string
		failed        map[string]string
		splicedErr    error
	}
	all := make([]probes, len(Compilers))
	parallel(2*len(Compilers), func(i int) {
		c := Compilers[i/2]
		if i%2 == 0 {
			all[i/2].hand, all[i/2].failed = g.describeEach(c, "", "", roots, wanted)
		} else {
			all[i/2].spliced, all[i/2].splicedErr = g.P.Describer.Describe(c, overlay, key, roots, wanted)
		}
	})
	full := len(wanted)
	for ci, compiler := range Compilers {
		hand, failed := all[ci].hand, all[ci].failed
		var kept []*SkeletonItem
		for _, item := range live {
			if reason, ok := failed[item.Job.Symbol]; ok {
				types.Set(item.Type, &Result{Result: "rejected", Reason: compiler + " cannot describe the hand type: " + reason})
				for _, element := range derived[item.Type].RowKeys {
					elements.Delete(element)
				}
				continue
			}
			kept = append(kept, item)
		}
		live = kept
		var w []string
		for _, s := range wanted {
			if _, ok := failed[s]; !ok {
				w = append(w, s)
			}
		}
		wanted = w
		if len(wanted) == 0 {
			return
		}
		spliced, splicedErr := all[ci].spliced, all[ci].splicedErr
		if len(wanted) != full {
			spliced, splicedErr = g.P.Describer.Describe(compiler, overlay, key, roots, wanted)
		}
		if splicedErr != nil {
			// Bisect: halves that compile are described together, so one broken skeleton costs log2(n) probes.
			// Each level's halves are probed concurrently, each in an overlay of its own; the results are then
			// taken in the order the one-at-a-time bisection (a stack, right half first) takes them.
			spliced = map[string]string{}
			type half struct {
				subset []*SkeletonItem
				found  map[string]string
				err    error
				parts  []*half
			}
			split := func(subset []*SkeletonItem) []*half {
				return []*half{{subset: subset[:len(subset)/2]}, {subset: subset[len(subset)/2:]}}
			}
			top := split(live)
			level := top
			for len(level) > 0 {
				parallel(len(level), func(i int) {
					h := level[i]
					if len(h.subset) == 0 {
						return
					}
					dir := fmt.Sprintf("%s-%d", alone, overlayCounter.Add(1))
					t, o, err := g.spliceAll(h.subset, places, derived)
					if err != nil {
						panic(err)
					}
					writePlaces(dir, t, o)
					subsetSymbols := map[string]bool{}
					for _, i := range h.subset {
						subsetSymbols[i.Job.Symbol] = true
					}
					h.found, h.err = g.P.Describer.Describe(compiler, dir, uniqueKey(dir), roots, sortedKeys(subsetSymbols))
				})
				var next []*half
				for _, h := range level {
					if h.err != nil && len(h.subset) > 1 {
						h.parts = split(h.subset)
						next = append(next, h.parts...)
					}
				}
				level = next
			}
			pending := append([]*half(nil), top...)
			for len(pending) > 0 {
				h := pending[len(pending)-1]
				pending = pending[:len(pending)-1]
				if len(h.subset) == 0 {
					continue
				}
				if h.err != nil {
					if len(h.subset) > 1 {
						pending = append(pending, h.parts...)
						continue
					}
					item := h.subset[0]
					reason := fmt.Sprintf("%s: the spliced :%s does not compile: %s", compiler, pkg, FirstError(h.err.Error()))
					types.Diverge(item.Type, "compile", reason)
					for _, element := range derived[item.Type].RowKeys {
						if element != item.Type {
							elements.Diverge(element, "compile", reason)
						}
					}
					continue
				}
				for k, v := range h.found {
					spliced[k] = v
				}
			}
		}
		for _, item := range live {
			text, ok := spliced[item.Job.Symbol]
			if !ok {
				continue
			}
			before, after := APIByName(hand[item.Job.Symbol]), APIByName(text)
			var differing []string
			names := map[string]bool{}
			for k := range before {
				names[k] = true
			}
			for k := range after {
				names[k] = true
			}
			for _, k := range sortedKeys(names) {
				if !sameLines(before, after, k) {
					differing = append(differing, k)
				}
			}
			if len(differing) > 0 {
				first := differing[0]
				if first == "" {
					first = "<type>"
				}
				types.Diverge(item.Type, "api", fmt.Sprintf("%s: %d member name(s) differ, first %s", compiler,
					len(differing), first))
			}
			for _, element := range derived[item.Type].RowKeys {
				if element == item.Type || !strings.Contains(element, "#") {
					continue
				}
				member := DMember(element)
				if sameLines(before, after, member) {
					continue
				}
				kind := "api"
				if sameStrings(WithoutAttributes(before[member]), WithoutAttributes(after[member])) {
					kind = "attributes"
				}
				detail := FirstDifference(strings.Join(before[member], "\n"), strings.Join(after[member], "\n"))
				elements.Diverge(element, kind, compiler+": "+detail)
				if (kind == "attributes" || sameStrings(withoutConst(before[member]), withoutConst(after[member]))) && ci == 0 {
					// The hand's attributes, when every overload of the member agrees: the port plan's "methods"
					// entry that reproduces them (porter-plan.md).
					seen := map[string]bool{}
					var attrs []string
					for _, line := range before[member] {
						a := AttributesOf(line)
						seen[strings.Join(a, " ")] = true
						attrs = a
					}
					if len(seen) == 1 {
						elements.SetHandAttributes(element, attrs)
					}
				}
			}
		}
	}
}

// sameLines is before.get(k) == after.get(k): a missing key is None, unequal to any list.
func sameLines(before, after map[string][]string, k string) bool {
	b, okB := before[k]
	a, okA := after[k]
	if okB != okA {
		return false
	}
	return sameStrings(b, a)
}

var (
	skeletonRejectedRe = py.Re(`(base|plan kind|annotation @?)\s?\S+`)
	skeletonPendingRe  = py.Re(`type \S+ is`)
)

// SummariseSkeletons is skeletons.summarise.
func SummariseSkeletons(sc *SkeletonCompare) *py.Dict {
	totals, elementTotals := py.NewCounter(), py.NewCounter()
	kinds, typeKinds, rejected, pending := py.NewCounter(), py.NewCounter(), py.NewCounter(), py.NewCounter()
	for _, k := range sc.Types.Keys() {
		r := sc.Types.Get(k)
		totals.Add(r.Result, 1)
		if r.Result == "diverged" {
			for _, kind := range strings.Split(r.Kind, "+") {
				typeKinds.Add(kind, 1)
			}
		}
		if r.Result == "rejected" {
			rejected.Add(skeletonRejectedRe.ReplaceAllString(r.Reason, "${1} X"), 1)
		}
	}
	totals.Add("types", len(sc.Items))
	for _, k := range sc.Elements.Keys() {
		r := sc.Elements.Get(k)
		elementTotals.Add(r.Result, 1)
		if r.Result == "diverged" {
			for _, kind := range strings.Split(r.Kind, "+") {
				kinds.Add(kind, 1)
			}
		}
		if r.Result == "pending" {
			pending.Add(skeletonPendingRe.ReplaceAllString(r.Reason, "type X is"), 1)
		}
	}
	declared := elementTotals.Get("reproduced") + elementTotals.Get("diverged")
	typeRate, elementRate := 0.0, 0.0
	if len(sc.Items) > 0 {
		typeRate = roundTo(float64(totals.Get("reproduced"))/float64(len(sc.Items)), 4)
	}
	if declared > 0 {
		elementRate = roundTo(float64(elementTotals.Get("reproduced"))/float64(declared), 4)
	}
	return py.NewDict().Set("types", totals.Dict()).Set("elements", elementTotals.Dict()).Set("typeRate", typeRate).
		Set("elementRate", elementRate).Set("typeDivergenceKinds", typeKinds.Dict()).
		Set("elementDivergenceKinds", kinds.Dict()).Set("rejected", rejected.MostCommon(-1)).
		Set("pending", pending.MostCommon(40)).Set("typesNotRead", sc.Skipped.Dict())
}

// ---- committed skeleton regions ----

// FoundRegion is one committed generated region: (rel, line, version, upstream, type, body).
type FoundRegion struct {
	Rel                           string
	Line                          int
	Version, Upstream, Type, Body string
}

// RegenFailure is one committed skeleton region that no longer regenerates as committed.
type RegenFailure struct{ Type, Msg string }

// RegenerateSkeletons is skeletons.regenerate: each file's skeleton regions derived again from the tree, with the
// bodies the file holds; a placeholder-free file is derived with --strip-pending. Files run concurrently.
func (g *Gate) RegenerateSkeletons(found []FoundRegion, scratch string) []RegenFailure {
	byFile := map[string][]FoundRegion{}
	for _, f := range found {
		byFile[f.Rel] = append(byFile[f.Rel], f)
	}
	rels := make([]string, 0, len(byFile))
	for r := range byFile {
		rels = append(rels, r)
	}
	sort.Strings(rels)
	failures := make([][]RegenFailure, len(rels))
	parallel(len(rels), func(i int) {
		rel := rels[i]
		entries := byFile[rel]
		text, err := py.ReadText(filepath.Join(g.Repo.Root, rel))
		if err != nil {
			panic(err)
		}
		var typeIDs []string
		for _, e := range entries {
			typeIDs = append(typeIDs, e.Type)
		}
		dir := filepath.Join(scratch, fmt.Sprintf("file-%d", i))
		if err := os.MkdirAll(dir, 0o755); err != nil {
			panic(err)
		}
		translated, replayed := committedBodies(entries)
		jdk := false
		for _, e := range entries {
			jdk = jdk || strings.HasPrefix(e.Upstream, "openjdk@")
		}
		// regenerate is one emit of the file's types, with or without the body translator.
		regenerate := func(translate bool) *EmitResult {
			result, _ := g.regenerateFile(text, typeIDs, translated, replayed, dir, translate)
			return result
		}
		// differs is "" when a region regenerates as committed, else the failure.
		differs := func(result *EmitResult, e FoundRegion) string {
			d, ok := result.Derived[e.Type]
			if !ok {
				reason, ok := result.Rejected[e.Type]
				if !ok {
					reason = "unknown"
				}
				return fmt.Sprintf("%s:%d: %s no longer gets a skeleton: %s", rel, e.Line, e.Type, reason)
			}
			again := RegionOf(result.Items[e.Type], d)
			_, rest, _ := strings.Cut(again, "\n")
			if k := strings.LastIndex(rest, End); k >= 0 {
				rest = rest[:k]
			}
			if e.Version != Generator || DigestText(rest) != DigestText(e.Body) {
				return fmt.Sprintf("%s:%d: regenerating %s with %s differs from the committed region (%s); "+
					"regenerate it (flint-porter --emit --in-place) in the same commit as the porter or plan change",
					rel, e.Line, e.Type, Generator, strings.Replace(strings.Replace(FirstDifference(DigestText(e.Body),
						DigestText(rest)), "hand ", "committed ", 1), "generated ", "regenerated ", 1))
			}
			return ""
		}
		// Pipeline output (--translate-bodies, --oracle) regenerates with the body translator: the bodies the
		// committed regions carry as translated, and the replays of those with a port:oracle unittest, written from
		// their committed goldens. A JDK region without either may come from a plain emit or from one with the
		// translator (its B33 constants), so it regenerates as committed by either.
		translate := len(translated) > 0 || len(replayed) > 0
		result := regenerate(translate)
		var other *EmitResult
		for _, e := range entries {
			failure := differs(result, e)
			if failure != "" && jdk && !translate {
				if other == nil {
					other = regenerate(true)
				}
				if differs(other, e) == "" {
					failure = ""
				}
			}
			if failure != "" {
				failures[i] = append(failures[i], RegenFailure{e.Type, failure})
			}
		}
	})
	var out []RegenFailure
	for _, f := range failures {
		out = append(out, f...)
	}
	return out
}

// regenerateFile is one emit of a committed file's types, as the gate regenerates them: with the body translator
// (the bodies its regions carry as translated, and the replays of those with a port:oracle unittest, written from
// their committed goldens) or without it. It returns the porter that emitted, whose oracle state the replays came
// from.
func (g *Gate) regenerateFile(text string, typeIDs []string, translated map[string]bool, replayed []string, dir string,
	translate bool) (*EmitResult, *Porter) {
	filled, open := WrittenBodies(text)
	// Each file gets its own universe and porter: Emit sets the universe's batch (as Python's regenerate does on
	// its own Universe), which must not leak into the comparison shapes or another file. The clone shares only
	// what nothing changes (Universe.Clone).
	p := &Porter{U: g.U.Clone(), Helper: g.P.Helper, Repo: g.Repo,
		Describer: g.P.Describer, NestedDropped: CommittedNestedDrops(text)}
	p.U.Jtree = g.Jtree // B34 and javac's signature types, as the pipeline emits them
	shared := g.P.Index()
	p.indexOnce.Do(func() { p.index = shared })
	if translate {
		p.U.Bodies = NewBodyTranslator(g.P.Helper.Path)
		p.U.Bodies.DeclaredKind = func(module string) string {
			places := p.Index()[module]
			if len(places) == 0 {
				return ""
			}
			return p.Repo.Text(places[0].Path)
		}
		p.U.Bodies.Only = translated
		if g.IR != nil {
			// --ir-adopt's bodies: a committed translated body the translator refuses regenerates through the FIR
			// passes, as the pipeline adopted it, when it carries its committed port:oracle replay (or oracle.json's
			// adoption lists its noOracle reason)
			p.U.Bodies.IR = g.adoption(p, translated, replayed)
		}
	}
	result, err := p.Emit(typeIDs, dir, filled, len(open) == 0, 1)
	if err != nil {
		panic(err)
	}
	if translate && len(replayed) > 0 {
		p.ReplayGoldens(result, replayed)
		if result, err = p.Emit(typeIDs, dir, filled, len(open) == 0, 1); err != nil {
			panic(err)
		}
	}
	return result, p
}

// adoption is the gate's IR comparison for one regeneration: it adopts only the committed translated bodies the
// translator refuses that have a committed replay, or a static noOracle reason oracle.json's adoption lists, with the
// IR's declaration facts for the porter's current batch.
func (g *Gate) adoption(p *Porter, translated map[string]bool, replayed []string) *IRComparison {
	verified := map[string]bool{}
	for _, el := range replayed {
		verified[el] = true
	}
	cmp := g.IR.Fork()
	cmp.Adopt, cmp.Land = true, true
	cmp.Allow = func(element string) bool {
		if !translated[element] {
			return false
		}
		return verified[element] || tables.AdoptsWithoutOracle(p.U.Bodies.staticNoOracle(element))
	}
	cmp.Declare = func() (ir.DeclInputs, int) { return NewPorterInputs(p, p.EmitState), p.EmitSerial }
	return cmp
}

var oracleLabelRe = regexp.MustCompile(`(?m)^@\("port:oracle ([^"]+)"`)

// committedBodies are the elements a file's committed regions carry as translated bodies, and those with a
// port:oracle replay.
func committedBodies(entries []FoundRegion) (map[string]bool, []string) {
	translated := map[string]bool{}
	var replayed []string
	for _, e := range entries {
		for _, s := range translatedSpans(e.Body) {
			translated[s.element] = true
		}
		for _, m := range oracleLabelRe.FindAllStringSubmatch(e.Body, -1) {
			replayed = append(replayed, m[1])
		}
	}
	sort.Strings(replayed)
	return translated, replayed
}

// ListedRegenerations is the baseline's "regenerationBlocked" check: a listed region's failure is accepted, and a
// listed region that regenerates as committed again fails until its entry is removed (the list only shrinks).
func ListedRegenerations(baseline *py.Dict, failed []RegenFailure) ([]string, map[string]bool) {
	listed := dictOf(baseline, "regenerationBlocked")
	hit := map[string]bool{}
	var out []string
	for _, f := range failed {
		if has2(listed, f.Type) {
			hit[f.Type] = true
			continue
		}
		out = append(out, f.Msg)
	}
	if listed != nil {
		keys := append([]string(nil), listed.Keys()...)
		sort.Strings(keys)
		for _, k := range keys {
			if !hit[k] {
				out = append(out, k+": listed under regenerationBlocked but its region now regenerates as committed; "+
					"remove it (the list only shrinks)")
			}
		}
	}
	return out, hit
}

// withoutConst is WithoutAttributes, also ignoring `const` and `inout`: an element that differs only in those is
// reproduced by its port plan "methods" entry too.
func withoutConst(lines []string) []string {
	out := WithoutAttributes(lines)
	for i, line := range out {
		line = strings.ReplaceAll(line+" ", " const ", " ")
		line = strings.ReplaceAll(line, " inout ", " ")
		out[i] = strings.TrimSuffix(line, " ")
	}
	return out
}
