// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"sync/atomic"

	"flint/tools/porter/internal/py"
)

// The R6 accessor shape per element (accessors.compare): every trivial getter and setter of a hand-ported class
// is derived, spliced over the hand member and described on DMD and LDC, and its row compared.

// AccessorEntry is one corpus accessor with its element id, job and hand row.
type AccessorEntry struct {
	AccessorItem
	Element string
	Job     GateJob
	Row     *Row
}

// readJob reads a job's Java type; Unsupported reasons count as types not read.
func (g *Gate) readJob(job GateJob) (*Item, error) {
	return g.P.Read(job.Project, job.Tag, job.Type, job.Kind)
}

// readAll reads the jobs of the given kinds concurrently: items in job order, and the reasons of those not read.
func (g *Gate) readAll(jobs []GateJob, kinds ...string) ([]*Item, []GateJob, *py.Counter) {
	var wanted []GateJob
	for _, j := range jobs {
		if has(kinds, j.Kind) {
			wanted = append(wanted, j)
		}
	}
	items := make([]*Item, len(wanted))
	errs := make([]error, len(wanted))
	parallel(len(wanted), func(i int) { items[i], errs[i] = g.readJob(wanted[i]) })
	skipped := py.NewCounter()
	var outItems []*Item
	var outJobs []GateJob
	for i := range wanted {
		if errs[i] != nil {
			if AsUnsupported(errs[i]) == nil {
				panic(errs[i])
			}
			skipped.Add(errs[i].Error(), 1)
			continue
		}
		outItems = append(outItems, items[i])
		outJobs = append(outJobs, wanted[i])
	}
	return outItems, outJobs, skipped
}

// AccessorCorpus is accessors.corpus over the gate's jobs: every trivial accessor of a mapped class with a ported
// or adapted row naming a D symbol.
func (g *Gate) AccessorCorpus(jobs []GateJob) ([]*AccessorEntry, *py.Counter) {
	items, read, skipped := g.readAll(jobs, "class")
	var out []*AccessorEntry
	for i, item := range items {
		job := read[i]
		for _, a := range AccessorsOf(item.Class) {
			element := job.Type + "#" + Signature(a.Method)
			row := g.U.Row(job.Project, job.Tag, element)
			if row == nil || (row.Status != "ported" && row.Status != "adapted") || row.DName() == "" {
				continue
			}
			out = append(out, &AccessorEntry{
				AccessorItem: AccessorItem{Accessor: a, TypeID: job.Type, Scope: item.Scope, Class: item.Class},
				Element:      element, Job: job, Row: row})
		}
	}
	return out, skipped
}

type outcome struct {
	ok     *bool // nil: unsupported
	reason string
}

func boolp(b bool) *bool { return &b }

var overlayCounter atomic.Int64

// uniqueKey names one overlay's content for the describe cache: never reused.
func uniqueKey(overlay string) string { return fmt.Sprintf("%s#%d", overlay, overlayCounter.Add(1)) }

// CompareAccessors is accessors.compare: (items, results, derived, skipped).
func (g *Gate) CompareAccessors(jobs []GateJob, scratch string) ([]*AccessorEntry, *Results,
	map[string]*DerivedAccessor, *py.Counter) {
	items, skipped := g.AccessorCorpus(jobs)
	results := NewResults()
	derived := map[string]*DerivedAccessor{}
	for _, item := range items {
		d, err := DeriveAccessor(&item.AccessorItem, g.U, nil)
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			results.Set(item.Element, &Result{Result: "unsupported", Reason: err.Error()})
			continue
		}
		derived[item.Element] = d
	}
	index := g.P.Index()
	byPackage := map[string][]*AccessorEntry{}
	for _, item := range items {
		if _, ok := derived[item.Element]; !ok {
			continue
		}
		module := item.Job.Module
		var owners []string
		for _, place := range index[module] {
			owners = append(owners, g.Repo.PackageOf(place.Path))
		}
		if len(owners) == 0 || owners[0] == "" {
			results.Set(item.Element, &Result{Result: "diverged", Kind: "api", Reason: "no package declares " + module})
			continue
		}
		byPackage[owners[0]] = append(byPackage[owners[0]], item)
	}
	pkgs := make([]string, 0, len(byPackage))
	for p := range byPackage {
		pkgs = append(pkgs, p)
	}
	sort.Strings(pkgs)
	parallel(len(pkgs), func(i int) {
		g.compareAccessorPackage(pkgs[i], byPackage[pkgs[i]], derived, results, index, filepath.Join(scratch, "overlay", pkgs[i]))
	})
	for _, item := range items {
		r := results.Get(item.Element)
		if r == nil || r.Result == "unsupported" {
			continue
		}
		d := derived[item.Element]
		if item.Row.Status != d.Status || !sameStrings(item.Row.Rules, d.Rules) {
			results.DivergeNew(item.Element, "mapping", fmt.Sprintf("row: hand %s %s, porter %s %s", item.Row.Status,
				pyList(item.Row.Rules), d.Status, pyList(d.Rules)))
		}
	}
	return items, results, derived, skipped
}

func sameStrings(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// AttributesOf is accessors.attributes_of: the function attributes a description line shows, less what the
// module and class decide.
func AttributesOf(line string) []string {
	tail := py.Fields(line[strings.LastIndex(line, ")")+1:])
	out := []string{}
	for _, a := range tail {
		switch a {
		case "@safe", "virtual", "final", "static", "abstract", "deprecated":
		default:
			out = append(out, a)
		}
	}
	return out
}

// MemberLines is accessors.member_lines.
func MemberLines(description, typeName, name string) []string {
	var out []string
	for _, line := range py.SplitLines(description, false) {
		if strings.HasPrefix(line, typeName+"."+name+"#") {
			out = append(out, line)
		}
	}
	return out
}

func (g *Gate) describeBoth(overlay, key string, roots, symbols []string) ([]map[string]string, []error) {
	found := make([]map[string]string, len(Compilers))
	errs := make([]error, len(Compilers))
	parallel(len(Compilers), func(i int) {
		found[i], errs[i] = g.P.Describer.Describe(Compilers[i], overlay, key, roots, symbols)
	})
	return found, errs
}

func (g *Gate) compareAccessorPackage(pkg string, group []*AccessorEntry, derived map[string]*DerivedAccessor,
	results *Results, index Index, overlay string) {
	roots := g.Repo.ImportPaths(pkg)
	set := map[string]bool{}
	for _, item := range group {
		set[item.Job.Symbol] = true
	}
	symbols := sortedKeys(set)
	declaring := g.Locator.Locate(roots, symbols)
	var fileOrder []Place
	files := map[Place][]*AccessorEntry{}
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
			results.Set(item.Element, &Result{Result: "diverged", Kind: "api",
				Reason: "the hand type is not declared in the package's import paths"})
			continue
		}
		if _, ok := files[*place]; !ok {
			fileOrder = append(fileOrder, *place)
		}
		files[*place] = append(files[*place], item)
	}
	// The hand descriptions: all at once, else one symbol at a time.
	hand := make([]map[string]string, len(Compilers))
	all, errs := g.describeBoth("", "", roots, symbols)
	for ci := range Compilers {
		if errs[ci] == nil {
			hand[ci] = all[ci]
			continue
		}
		each := make([]map[string]string, len(symbols))
		parallel(len(symbols), func(i int) {
			each[i], _ = g.P.Describer.Describe(Compilers[ci], "", "", roots, symbols[i:i+1])
		})
		hand[ci] = map[string]string{}
		for _, e := range each {
			for k, v := range e {
				hand[ci][k] = v
			}
		}
	}
	handAttributes := map[string][]string{}

	var attributesMu sync.Mutex
	attempt := func(edits []*AccessorEntry, useSafe bool) map[string]outcome {
		// Each attempt splices into an overlay of its own: the halves of a bisection run concurrently.
		overlay := fmt.Sprintf("%s-%d", overlay, overlayCounter.Add(1))
		inEdits := map[*AccessorEntry]bool{}
		for _, e := range edits {
			inEdits[e] = true
		}
		out := map[string]outcome{}
		for _, place := range fileOrder {
			var touched []*AccessorEntry
			for _, item := range files[place] {
				if inEdits[item] {
					touched = append(touched, item)
				}
			}
			if len(touched) == 0 {
				continue
			}
			text := g.Repo.Text(place.Path)
			var typeOrder []string
			byType := map[string][]*AccessorEntry{}
			for _, item := range touched {
				name := lastPart(item.Job.Symbol)
				if _, ok := byType[name]; !ok {
					typeOrder = append(typeOrder, name)
				}
				byType[name] = append(byType[name], item)
			}
			for _, typeName := range typeOrder {
				var changes []MemberChange
				for _, i := range byType[typeName] {
					d := derived[i.Element]
					t := d.Text
					if useSafe {
						t = d.SafeText
					}
					changes = append(changes, MemberChange{d.Name, d.Arity, t})
				}
				next, err := SpliceMembers(text, typeName, changes)
				if err != nil {
					for _, i := range byType[typeName] {
						out[i.Element] = outcome{nil, err.Error()}
					}
					continue
				}
				text = next
			}
			rel, err := filepath.Rel(place.Root, place.Path)
			if err != nil {
				panic(err)
			}
			writeText(filepath.Join(overlay, rel), text)
		}
		var live []*AccessorEntry
		wantedSet := map[string]bool{}
		for _, e := range edits {
			if _, done := out[e.Element]; !done {
				live = append(live, e)
				wantedSet[e.Job.Symbol] = true
			}
		}
		if len(wantedSet) == 0 {
			return out
		}
		wanted := sortedKeys(wantedSet)
		spliced, errs := g.describeBoth(overlay, uniqueKey(overlay), roots, wanted)
		for ci, compiler := range Compilers {
			if errs[ci] != nil {
				if len(live) > 1 {
					return nil
				}
				out[live[0].Element] = outcome{boolp(false), compiler + ": does not compile: " + FirstError(errs[ci].Error())}
				return out
			}
			for _, item := range live {
				symbol := item.Job.Symbol
				d := derived[item.Element]
				text, ok := hand[ci][symbol]
				if !ok {
					out[item.Element] = outcome{boolp(false), compiler + ": the hand type does not compile alone"}
					continue
				}
				before := MemberLines(text, lastPart(symbol), d.Name)
				if ci == 0 && len(before) == 1 {
					attributesMu.Lock()
					handAttributes[item.Element] = AttributesOf(before[0])
					attributesMu.Unlock()
				}
				after := MemberLines(spliced[ci][symbol], lastPart(symbol), d.Name)
				if _, done := out[item.Element]; !sameStrings(before, after) && !done {
					out[item.Element] = outcome{boolp(false), fmt.Sprintf("%s: hand `%s` porter `%s`", compiler,
						strings.Join(before, " / "), strings.Join(after, " / "))}
				}
			}
		}
		for _, item := range live {
			if _, done := out[item.Element]; !done {
				out[item.Element] = outcome{boolp(true), ""}
			}
		}
		return out
	}
	var settle func(edits []*AccessorEntry, useSafe bool) map[string]outcome
	settle = func(edits []*AccessorEntry, useSafe bool) map[string]outcome {
		if out := attempt(edits, useSafe); out != nil {
			return out
		}
		if len(edits) == 1 {
			return map[string]outcome{edits[0].Element: {boolp(false), "does not compile"}}
		}
		middle := len(edits) / 2
		// The halves hold different elements, so they settle concurrently and merge as the sequential walk did.
		halves := make([]map[string]outcome, 2)
		parallel(2, func(i int) {
			if i == 0 {
				halves[0] = settle(edits[:middle], useSafe)
			} else {
				halves[1] = settle(edits[middle:], useSafe)
			}
		})
		merged := halves[0]
		for k, v := range halves[1] {
			merged[k] = v
		}
		return merged
	}
	var every []*AccessorEntry
	for _, place := range fileOrder {
		every = append(every, files[place]...)
	}
	out := settle(every, false)
	var retry []*AccessorEntry
	for _, i := range every {
		if o := out[i.Element]; o.ok != nil && !*o.ok && strings.Contains(o.reason, "does not compile") {
			retry = append(retry, i)
		}
	}
	bodyProblem := map[string]string{}
	if len(retry) > 0 {
		again := settle(retry, true)
		for _, item := range retry {
			if again[item.Element].ok != nil {
				bodyProblem[item.Element] = out[item.Element].reason
				out[item.Element] = again[item.Element]
			}
		}
	}
	for _, item := range every {
		o := out[item.Element]
		var r *Result
		switch {
		case o.ok == nil:
			r = &Result{Result: "unsupported", Reason: o.reason}
		case *o.ok:
			r = &Result{Result: "reproduced"}
		default:
			r = &Result{Result: "diverged", Kind: "api", Reason: o.reason}
		}
		if attrs, ok := handAttributes[item.Element]; ok {
			a := attrs
			r.HandAttributes = &a
		}
		results.Set(item.Element, r)
		if problem, ok := bodyProblem[item.Element]; ok {
			results.DivergeNew(item.Element, "body", "the derived body does not compile against the hand class: "+
				py.Tail(problem, 300))
		}
	}
}

// subKeepingTypeVariable is re.sub(r'(type(?! variable)|generic type|annotation|parameter annotation) \S+',
// r'\1 X', reason): RE2 has no lookahead, so a `type variable` match is skipped by hand.
var reasonWordRe = py.Re(`(type|generic type|annotation|parameter annotation) \S+`)

func subReason(reason string) string {
	var b strings.Builder
	pos := 0
	for pos <= len(reason) {
		loc := reasonWordRe.FindStringSubmatchIndex(reason[pos:])
		if loc == nil {
			break
		}
		start := pos + loc[0]
		word := reason[pos+loc[2] : pos+loc[3]]
		if word == "type" && strings.HasPrefix(reason[start+4:], " variable") {
			// Python: no match at this position; try the next one.
			b.WriteString(reason[pos : start+1])
			pos = start + 1
			continue
		}
		b.WriteString(reason[pos:start] + word + " X")
		pos += loc[1]
	}
	b.WriteString(reason[pos:])
	return b.String()
}

// SummariseAccessors is accessors.summarise.
func SummariseAccessors(items []*AccessorEntry, results *Results, skipped *py.Counter) *py.Dict {
	totals := py.NewCounter()
	byKind := map[string]*py.Counter{}
	reasons, divergences := py.NewCounter(), py.NewCounter()
	for _, item := range items {
		r := results.Get(item.Element)
		if r == nil {
			r = &Result{Result: "unsupported", Reason: "not compared"}
		}
		totals.Add("elements", 1)
		totals.Add(r.Result, 1)
		if byKind[item.Kind] == nil {
			byKind[item.Kind] = py.NewCounter()
		}
		byKind[item.Kind].Add("elements", 1)
		byKind[item.Kind].Add(r.Result, 1)
		switch r.Result {
		case "unsupported":
			reasons.Add(subReason(r.Reason), 1)
		case "diverged":
			for _, k := range strings.Split(r.Kind, "+") {
				divergences.Add(k, 1)
			}
		}
	}
	accepted := totals.Get("reproduced") + totals.Get("diverged")
	kinds := py.NewDict()
	for _, k := range sortedCounterKeys(byKind) {
		kinds.Set(k, byKind[k].Dict())
	}
	rate, acceptedRate := 0.0, 0.0
	if totals.Get("elements") > 0 {
		rate = roundTo(float64(totals.Get("reproduced"))/float64(totals.Get("elements")), 4)
	}
	if accepted > 0 {
		acceptedRate = roundTo(float64(totals.Get("reproduced"))/float64(accepted), 4)
	}
	return py.NewDict().Set("totals", totals.Dict()).Set("byKind", kinds).Set("rate", rate).
		Set("acceptedRate", acceptedRate).Set("divergenceKinds", divergences.Dict()).
		Set("unsupported", reasons.MostCommon(-1)).Set("typesNotRead", skipped.Dict())
}
