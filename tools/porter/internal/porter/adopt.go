// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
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
		} else {
			fmt.Fprintf(stdout, "refused %s: %s\n", r.Type, r.Reason)
			status = 1
		}
	}
	return status
}
