// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"
)

// Adoption (`flint-porter --adopt TYPE...`): a hand-ported class or interface whose whole skeleton the rules derive
// (nothing pending, no body left to write) is replaced by the porter's generated region, and its rows take the
// porter's rows with port-skeleton provenance. From then on the gate regenerates it like any emitted region instead
// of comparing it with a hand port. The hand declaration's leading doc comment goes too: the region carries the
// Javadoc's. Types whose skeleton is incomplete, does not compile beside the module, or needs a dependency the
// package lacks are refused with the reason.

// leadingDocStart moves a declaration's start up over the doc comment (`///` lines, `/++ +/` or `/** */`) and blank
// attribute lines right above it.
func leadingDocStart(source string, start int) int {
	for start > 0 {
		previous := LineStart(source, start-1)
		line := py.Strip(source[previous : start-1])
		switch {
		case strings.HasPrefix(line, "///"):
			start = previous
			continue
		case strings.HasSuffix(line, "+/") || strings.HasSuffix(line, "*/"):
			opener := "/++"
			if strings.HasSuffix(line, "*/") {
				opener = "/**"
			}
			at := strings.LastIndex(source[:start], opener)
			if at < 0 {
				return start
			}
			start = LineStart(source, at)
			continue
		}
		return start
	}
	return start
}

// AdoptResult is one type's adoption outcome.
type AdoptResult struct {
	Type, Path, Reason string
	Adopted            bool
}

// Adopt replaces the hand declarations of the given types by their generated regions, in place.
func (g *Gate) Adopt(types []string, scratch string) []AdoptResult {
	only := map[string]bool{}
	for _, t := range types {
		only[t] = true
	}
	jobs := GateCorpus(g.U, only)
	sc := g.CompareSkeletons(jobs, scratch)
	index := g.P.Index()
	var out []AdoptResult
	texts := map[string]string{}
	var order []string
	rows := map[string]*py.Dict{}
	for _, item := range sc.Items {
		res := AdoptResult{Type: item.Type}
		d := sc.Derived[item.Type]
		r := sc.Types.Get(item.Type)
		switch {
		case d == nil:
			reason := "no skeleton"
			if r != nil {
				reason = r.Reason
			}
			res.Reason = reason
		case len(d.Pending) > 0:
			res.Reason = fmt.Sprintf("%d member(s) pending", len(d.Pending))
		case len(d.Bodies) > 0:
			res.Reason = fmt.Sprintf("%d body(ies) to write", len(d.Bodies))
		case r == nil || r.Result == "rejected" || hasKind(r.Kind, "compile") || hasKind(r.Kind, "dependency"):
			reason := "not compared"
			if r != nil {
				reason = r.Result + " " + r.Kind + ": " + r.Reason
			}
			res.Reason = reason
		}
		if res.Reason != "" {
			out = append(out, res)
			continue
		}
		places := index[headPart(item.Job.Symbol)]
		var place *Place
		for _, p := range places {
			if strings.Contains(g.Repo.Text(p.Path), "class "+lastPart(item.Job.Symbol)) ||
				strings.Contains(g.Repo.Text(p.Path), "interface "+lastPart(item.Job.Symbol)) {
				p := p
				place = &p
				break
			}
		}
		if place == nil {
			res.Reason = "no module declares the hand type"
			out = append(out, res)
			continue
		}
		text, ok := texts[place.Path]
		if !ok {
			text = g.Repo.Text(place.Path)
			order = append(order, place.Path)
		}
		spans, err := Declarations(text)
		span, found := spans.Get(lastPart(item.Job.Symbol))
		if err != nil || !found {
			res.Reason = "cannot find the hand declaration"
			out = append(out, res)
			continue
		}
		item.Item.Symbol = item.Job.Symbol
		region := strings.TrimSuffix(RegionOf(item.Item, d), "\n")
		start := leadingDocStart(text, span.Start)
		text = text[:start] + region + text[span.End:]
		if imports := ImportBlock(text, d.Text, d.Imports); imports != "" {
			text = insertImports(text, imports)
		}
		texts[place.Path] = text
		repo := *g.U.Pin(item.Project, item.Tag).Repo
		if rows[repo] == nil {
			rows[repo] = py.NewDict()
		}
		for _, element := range d.RowKeys {
			rs := d.Rows[element]
			row := py.NewDict().Set("status", rs.Status)
			if element == item.Type {
				row.Set("d", item.Job.Symbol)
			} else {
				row.Set("d", MemberSymbol(item.Job.Symbol, element))
			}
			if len(rs.Rules) > 0 {
				rules := make([]any, len(rs.Rules))
				for i, rule := range rs.Rules {
					rules[i] = rule
				}
				row.Set("rules", rules)
			}
			row.Set("generated", Generator)
			rows[repo].Set(element, row)
		}
		res.Adopted, res.Path = true, place.Path
		out = append(out, res)
	}
	for _, path := range order {
		writeText(path, texts[path])
	}
	repos := make([]string, 0, len(rows))
	for repo := range rows {
		repos = append(repos, repo)
	}
	sort.Strings(repos)
	for _, repo := range repos {
		replaceRows(filepath.Join(g.U.Root, "api", repo, "mapping.json"), rows[repo])
	}
	return out
}

// replaceRows writes rows into a mapping.json, one element per line, replacing existing rows (hand rows included:
// adoption hands the type to the porter) and inserting new ones after their type's last row.
func replaceRows(path string, rows *py.Dict) {
	data, err := py.ReadText(path)
	if err != nil {
		panic(err)
	}
	lines := strings.Split(data, "\n")
	start := -1
	for n, line := range lines {
		if strings.HasPrefix(line, `"elements":`) {
			start = n
			break
		}
	}
	isElement := func(n int, line string) bool {
		return n > start && strings.HasPrefix(line, `"`) && strings.Contains(line, `":{`)
	}
	keys := map[string]int{}
	last := map[string]int{}
	lastElement := -1
	for n, line := range lines {
		if !isElement(n, line) {
			continue
		}
		lastElement = n
		head, _, _ := strings.Cut(line, `":{`)
		var key string
		if err := json.Unmarshal([]byte(head+`"`), &key); err != nil {
			panic(err)
		}
		keys[key] = n
		t, _, _ := strings.Cut(typeSplitRe.Split(key, 2)[0], "#")
		last[t] = n
	}
	inserts := map[int][]string{}
	elements := append([]string(nil), rows.Keys()...)
	sort.Strings(elements)
	for _, element := range elements {
		row, _ := rows.Get(element)
		text := py.Quote(element) + ":" + py.Dumps(row, -1, false, true)
		if n, ok := keys[element]; ok {
			lines[n] = text
			continue
		}
		t, _, _ := strings.Cut(element, "#")
		anchor, ok := last[t]
		if !ok {
			anchor = lastElement
		}
		inserts[anchor] = append(inserts[anchor], text)
	}
	var out []string
	for n, line := range lines {
		out = append(out, line)
		out = append(out, inserts[n]...)
	}
	lastOut := -1
	for n, line := range out {
		if isElement(n, line) {
			lastOut = n
		}
	}
	for n, line := range out {
		if isElement(n, line) {
			out[n] = strings.TrimRight(line, ",")
			if n < lastOut {
				out[n] += ","
			}
		}
	}
	if err := os.WriteFile(path, []byte(strings.Join(out, "\n")), 0o644); err != nil {
		panic(err)
	}
}

// AdoptMain is `flint-porter --helper H --cache C --adopt TYPE...`.
func AdoptMain(root, helper, cache string, types []string, stdout, stderr io.Writer) int {
	abs, err := filepath.Abs(cache)
	if err != nil {
		panic(err)
	}
	scratch, err := os.MkdirTemp("", "flint-porter-adopt-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(scratch)
	repo := NewRepo(root)
	p := &Porter{U: NewUniverse(root, abs), Helper: NewHelper(helper), Repo: repo}
	p.Describer = NewDescriber(repo, filepath.Join(scratch, "describe"))
	g := &Gate{Helper: helper, Cache: abs, Repo: repo, U: p.U, P: p,
		Locator: &Locator{Repo: repo, Scratch: filepath.Join(scratch, "locate")}, Blocked: map[string]string{}}
	status := 0
	for _, r := range g.Adopt(types, scratch) {
		if r.Adopted {
			rel, _ := filepath.Rel(root, r.Path)
			fmt.Fprintf(stdout, "adopted %s (%s)\n", r.Type, rel)
			continue
		}
		// a partly hand-designed type: adopted with its hand body as the region's port:hand block (P4)
		if k := g.AdoptKeepingHand(r.Type, scratch); k.Adopted {
			rel, _ := filepath.Rel(root, k.Path)
			fmt.Fprintf(stdout, "adopted %s (%s), keeping its hand members in port:hand (%s)\n", r.Type, rel, r.Reason)
		} else {
			fmt.Fprintf(stdout, "refused %s: %s; keeping its hand members: %s\n", r.Type, r.Reason, k.Reason)
			status = 1
		}
	}
	return status
}

// ---- adoption that keeps the hand design (P4) ----

// AdoptKeepingHand adopts a hand-ported JDK type whose D port is partly hand-designed (an engine, a deviation): its
// whole hand body becomes the region's port:hand block, so the porter owns the declaration and its later re-emits
// add the Java members it can derive, while every hand member, engine hook and field stays as written. The hand
// declaration's own doc comment stays above the region, beside the Javadoc's. Rows are not touched: the hand rows
// keep describing the hand members. Refused, with the reason, when the type is not in its R1 leaf, its generated
// header (kind and bases, from the port plan) differs from the hand one, or the region's API on DMD or LDC differs
// from the hand type's.
func (g *Gate) AdoptKeepingHand(typeID string, scratch string) AdoptResult {
	res := AdoptResult{Type: typeID}
	u := g.U
	entry, ok := u.Types[typeID]
	if !ok || !IsJDK(u, typeID) {
		res.Reason = "not a pinned JDK type"
		return res
	}
	pkg := str(entry.T.Package)
	name := sliceFrom(typeID, py.Len(pkg)+1)
	if strings.Contains(name, ".") {
		res.Reason = "a nested type: adopt its outer type"
		return res
	}
	module, symbol := JDKLeaf(pkg, name)
	places := g.P.Index()[module]
	if len(places) == 0 {
		res.Reason = "no " + module + " leaf declares it (rule 1)"
		return res
	}
	place := places[0]
	text := g.Repo.Text(place.Path)
	for _, r := range mustRegions(text) {
		if r.Type == typeID {
			res.Reason = "already a generated region"
			return res
		}
	}
	spans, err := Declarations(text)
	span, found := spans.Get(name)
	if err != nil || !found {
		res.Reason = "cannot find the hand declaration in " + module
		return res
	}
	declaration := text[span.Start:span.End]
	tokens := Scan(declaration)
	open := firstBrace(tokens)
	if open < 0 {
		res.Reason = "the hand declaration has no body"
		return res
	}
	closing, err := Matching(tokens, open)
	if err != nil {
		res.Reason = err.Error()
		return res
	}
	block := handBlockOf(declaration[tokens[open].Off+1 : tokens[closing].Off])
	item, err := g.P.Read(entry.Project, entry.Tag, typeID, entry.T.Kind)
	if err != nil {
		res.Reason = err.Error()
		return res
	}
	pkgName := g.Repo.PackageOf(place.Path)
	item.DefaultPlan = DefaultPlan(item)
	item.Module, item.Symbol, item.Place, item.Package, item.JDK = module, symbol, place, pkgName, true
	item.Scope.SelfRow = &Row{Status: "predicted", D: &item.Symbol, Predicted: true}
	g.P.NestItems(item)
	roots := g.Repo.ImportPaths(pkgName)
	group := packageGroup{pkgName, append([]*Item{item}, item.Descendants()...), roots}
	facts := g.P.baseFacts([]packageGroup{group}, Compilers[0], "", "")[0]
	dropped := map[string]string{}
	overlay := filepath.Join(scratch, "adopt-"+strings.ReplaceAll(typeID, ".", "-"))
	// a nested type (R13) the compile check points into is dropped alone, as in an emit, and the region derived
	// again; its pending line records why, so the gate regenerates it the same way
	predict, batch := u.Predict, u.Batch
	defer func() { u.Predict, u.Batch = predict, batch }()
	for attempt := 0; attempt < 8; attempt++ {
		// the type is a batch of its own, as the gate regenerates it: its nested types are predicted unless dropped
		u.Predict, u.Batch = true, map[string]bool{typeID: true}
		for _, n := range item.Descendants() {
			if _, gone := dropped[n.Type]; !gone {
				u.Batch[n.Type] = true
			}
		}
		d, err := DeriveTree(item, u, facts, map[string][]string{HandKey(typeID): block}, true, dropped, nil)
		if err != nil {
			res.Reason = err.Error()
			return res
		}
		if hand, generated := declarationHead(declaration), declarationHead(d.Text); hand != generated {
			res.Reason = fmt.Sprintf("the generated header `%s` differs from the hand one `%s` (port plan kind or "+
				"interfaces)", generated, hand)
			return res
		}
		region := strings.TrimSuffix(RegionOf(item, d), "\n")
		next := text[:span.Start] + region + text[span.End:]
		used, named := newUsed(), codeIdentifiers(region) // only what the code uses, as Render imports
		for _, k := range d.Imports.Keys {
			if named[k] {
				used.Set(k, d.Imports.M[k])
			}
		}
		if imports := ImportBlock(next, d.Text, used); imports != "" {
			next = insertImports(next, imports)
		}
		files := Files{place: next}
		os.RemoveAll(overlay)
		writeOverlay(overlay, files)
		retry := false
		for _, compiler := range Compilers {
			before, err := g.P.Describer.Describe(compiler, "", "", roots, []string{symbol})
			if err != nil {
				res.Reason = compiler + ": the hand type does not describe: " + py.Tail(err.Error(), 300)
				return res
			}
			after, err := g.P.Describer.Describe(compiler, overlay, overlayKey(files), roots, []string{symbol})
			if err != nil {
				if culprits := nestedCulprits(err.Error(), next, d); len(culprits) > 0 {
					for id, why := range culprits {
						dropped[id] = "does not compile (" + compiler + "): " + why
					}
					retry = true
					break
				}
				res.Reason = compiler + ": the region does not compile: " + FirstError(err.Error())
				return res
			}
			if before[symbol] != after[symbol] {
				res.Reason = compiler + ": the region's API differs from the hand type's: " +
					FirstDifference(before[symbol], after[symbol])
				return res
			}
		}
		if retry {
			continue
		}
		writeText(place.Path, next)
		res.Adopted, res.Path = true, place.Path
		return res
	}
	res.Reason = "the nested types did not settle"
	return res
}

var adoptDiagnosticRe = regexp.MustCompile(`(?m)^\S+\((\d+)[,\d]*\): (Error: .*)$`)

// nestedCulprits are the nested types (R13) a module's compile errors point into, with the first error of each.
func nestedCulprits(diagnostics, text string, d *Derived) map[string]string {
	out := map[string]string{}
	lines := len(py.SplitLines(text, true))
	spans := nestedSpans(text, 0, lines, d)
	for _, m := range adoptDiagnosticRe.FindAllStringSubmatch(diagnostics, -1) {
		if id := innermostNested(spans, atoi(m[1])); id != "" {
			if _, seen := out[id]; !seen {
				out[id] = py.Strip(m[2])
			}
		}
	}
	return out
}

// handBlockOf is a hand class body as hand block lines: one level of indentation less, without the blank lines
// around it.
func handBlockOf(body string) []string {
	var lines []string
	for _, line := range strings.Split(strings.Trim(body, "\n"), "\n") {
		lines = append(lines, strings.TrimPrefix(line, "    "))
	}
	for len(lines) > 0 && strings.TrimSpace(lines[0]) == "" {
		lines = lines[1:]
	}
	for len(lines) > 0 && strings.TrimSpace(lines[len(lines)-1]) == "" {
		lines = lines[:len(lines)-1]
	}
	return lines
}

// declarationHead is a type declaration's header, from its first token outside comments to its opening brace,
// with whitespace collapsed.
func declarationHead(text string) string {
	tokens := Scan(text)
	open := firstBrace(tokens)
	if open < 0 {
		return ""
	}
	var words []string
	for _, t := range tokens[:open] {
		words = append(words, t.Text)
	}
	head := strings.Join(words, " ")
	for _, punct := range []string{" ,", " (", "( ", " )", " !", "! "} {
		head = strings.ReplaceAll(head, punct, strings.TrimSpace(punct))
	}
	return head
}
