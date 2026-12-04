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
	"runtime/debug"
	"sort"
	"strings"
	"time"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"

	"flint/tools/porter/internal/tables"
)

// The skeletons.py command line: --yield, --render and --emit.

// Job is one Java type offered to the porter.
type Job struct {
	Project, Tag, Type, Kind string
	Members                  int
}

func truthy(v any) bool {
	switch x := v.(type) {
	case nil:
		return false
	case bool:
		return x
	case string:
		return x != ""
	case float64:
		return x != 0
	case []any:
		return len(x) > 0
	case map[string]any:
		return len(x) > 0
	}
	return true
}

// DeferredTypes is skeletons.deferred_types: every public class and interface of a pinned, mapped upstream whose
// type row is not ported.
func DeferredTypes(u *Universe) []Job {
	var jobs []Job
	for _, m := range u.Manifests {
		pin := u.Pin(m.Project, m.Version)
		if pin == nil || pin.Repo == nil || u.Classifiers[*pin.Repo] == nil || truthy(pin.SignaturesOnly) {
			continue
		}
		if u.Project != "" && m.Project != u.Project {
			continue
		}
		c := u.Classifiers[*pin.Repo]
		for _, t := range m.Types {
			if str(t.Visibility) != "public" || (t.Kind != "class" && t.Kind != "interface") {
				continue
			}
			if _, row := c.Classify(t.ID); row != nil {
				s := row.Status
				if (s == "ported" || s == "adapted" || s == "excluded") && (row.Category == nil || *row.Category != "deferred") {
					continue
				}
			}
			jobs = append(jobs, Job{m.Project, m.Version, t.ID, t.Kind, len(t.Members)})
		}
	}
	return jobs
}

var (
	rejectedReasonRe = py.Re(`(base|type|plan kind|annotation @?)\s?\S+`)
	pendingReasonRe  = py.Re(`type \S+ is`)
)

// YieldReport is skeletons.yield_report.
func (p *Porter) YieldReport() *py.Dict {
	jobs := DeferredTypes(p.U)
	types := make([]string, len(jobs))
	for i, j := range jobs {
		types[i] = j.Type
	}
	p.PrefetchSources(types)
	totals, rejected, pending := py.NewCounter(), py.NewCounter(), py.NewCounter()
	for _, job := range jobs {
		totals.Add("types", 1)
		d, err := func() (*Derived, error) {
			item, err := p.Read(job.Project, job.Tag, job.Type, job.Kind)
			if err != nil {
				return nil, err
			}
			item.DefaultPlan = DefaultPlan(item)
			return Derive(item, p.U, Facts{}, nil, false)
		}()
		if err != nil {
			if AsUnsupported(err) == nil {
				panic(err)
			}
			rejected.Add(rejectedReasonRe.ReplaceAllString(err.Error(), "${1} X"), 1)
			continue
		}
		totals.Add("skeletons", 1)
		if len(d.Pending) == 0 {
			totals.Add("complete", 1)
		} else {
			totals.Add("partial", 1)
		}
		totals.Add("declared", len(d.Rows))
		totals.Add("bodies", len(d.Bodies))
		totals.Add("mechanical", len(d.Rows)-1-len(d.Bodies))
		totals.Add("pendingDeclarations", len(d.Pending))
		for _, reason := range d.pendingValues() {
			pending.Add(pendingReasonRe.ReplaceAllString(reason, "type X is"), 1)
		}
	}
	return py.NewDict().Set("totals", totals.Dict()).Set("rejected", rejected.MostCommon(25)).
		Set("pending", pending.MostCommon(25))
}

// pendingValues is d['pending'].values() in insertion order.
func (d *Derived) pendingValues() []string {
	out := make([]string, 0, len(d.pendingOrder))
	for _, k := range d.pendingOrder {
		out = append(out, d.Pending[k])
	}
	return out
}

// pyList is repr() of a list of strings.
func pyList(items []string) string {
	quoted := make([]string, len(items))
	for i, s := range items {
		quoted[i] = "'" + strings.ReplaceAll(strings.ReplaceAll(s, `\`, `\\`), "'", `\'`) + "'"
	}
	return "[" + strings.Join(quoted, ", ") + "]"
}

// RenderType is skeletons.py --render: the skeleton and rows for one type, or (message, 2).
func (p *Porter) RenderType(typeID string, stdout, stderr io.Writer) int {
	entry, ok := p.U.Types[typeID]
	if !ok {
		fmt.Fprintf(stderr, "Traceback (most recent call last):\nKeyError: '%s'\n", typeID)
		return 1
	}
	d, err := func() (*Derived, error) {
		item, err := p.Read(entry.Project, entry.Tag, typeID, entry.T.Kind)
		if err != nil {
			return nil, err
		}
		kind := "class"
		if item.Class.Kind == "interface" {
			kind = "interface"
		}
		item.DefaultPlan = &Plan{Kind: &kind}
		return Derive(item, p.U, Facts{}, nil, false)
	}()
	if err != nil {
		if AsUnsupported(err) == nil {
			panic(err)
		}
		fmt.Fprintf(stderr, "error: %s\n", err.Error())
		return 2
	}
	fmt.Fprintln(stdout, d.Text)
	elements := append([]string(nil), d.RowKeys...)
	sort.Strings(elements)
	for _, element := range elements {
		pending := ""
		if d.IsBody(element) {
			pending = " (body pending)"
		}
		rs := d.Rows[element]
		fmt.Fprintf(stdout, "// row %s: %s %s%s\n", element, rs.Status, pyList(rs.Rules), pending)
	}
	return 0
}

// RenderEach renders every type id a file lists (one per line), each as `--render` would, framed for the
// differential test (tools/porter/difftest.py): `=== <type> rc=<status>`, its stdout, `--- stderr`, its stderr.
// It exists so one process can render thousands of types; it is not a skeletons.py flag.
func (p *Porter) RenderEach(path string, stdout io.Writer) int {
	text, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var types []string
	for _, line := range strings.Split(string(text), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			types = append(types, line)
		}
	}
	p.PrefetchSources(types)
	for _, t := range types {
		var out, errOut strings.Builder
		status := func() (status int) {
			defer func() {
				if r := recover(); r != nil {
					fmt.Fprintf(&errOut, "Traceback (most recent call last):\n%v\n", r)
					status = 1
				}
			}()
			return p.RenderType(t, &out, &errOut)
		}()
		fmt.Fprintf(stdout, "=== %s rc=%d\n%s--- stderr\n%s", t, status, out.String(), errOut.String())
	}
	return 0
}

// EmitTypes is skeletons.emit_types: the public top-level classes and interfaces a list of Java packages or type
// ids names that are deferred or already carry a skeleton.
func EmitTypes(u *Universe, selectors []string) []string {
	deferred := emitCandidates(u)
	found := map[string]bool{}
	for _, selector := range selectors {
		if _, ok := u.Types[selector]; ok {
			found[selector] = true
			continue
		}
		for t := range deferred {
			entry, ok := u.Types[t]
			if !ok {
				panic("KeyError: " + t)
			}
			if str(entry.T.Package) != selector || entry.T.Package == nil {
				continue
			}
			rest := sliceFrom(t, py.Len(selector)+1)
			if t == selector+"."+rest && !strings.Contains(rest, ".") {
				found[t] = true
			}
		}
	}
	return sortedKeys(found)
}

// emitCandidates are the types a package selector offers: the deferred types and those with generated rows.
func emitCandidates(u *Universe) map[string]bool {
	deferred := map[string]bool{}
	for _, j := range DeferredTypes(u) {
		deferred[j.Type] = true
	}
	for _, t := range u.RowOrder {
		if g, ok := u.Rows[t].Generated.(string); ok && strings.HasPrefix(g, "port-skeleton/") {
			deferred[t] = true
		} else if !ok && u.Rows[t].Generated != nil && strings.HasPrefix(pyStr(u.Rows[t].Generated), "port-skeleton/") {
			deferred[t] = true
		}
	}
	// java.lang.Object is D's own Object (druntime, R11/R23): never a generated class, which D rejects by name
	delete(deferred, "java.lang.Object")
	// the marker interfaces a D port leaves out of every base list (Serializable, Cloneable) get no D declaration
	for _, marker := range tables.DroppedBases() {
		delete(deferred, marker)
	}
	return deferred
}

// EmitOptions are the --emit command's options.
type EmitOptions struct {
	Selectors    []string
	Output       string // --output DIR, or "" for --in-place
	InPlace      bool
	StripPending bool
	// Oracle lands a translated body only when its Temurin replay passes on DMD and LDC (needs --translate-bodies).
	Oracle bool
	// TV runs translation validation after the oracle (--tv): every replayed body, base tree against opt tree.
	TV bool
}

// EmitMain is skeletons.emit_main.
func (p *Porter) EmitMain(opts EmitOptions, stdout, stderr io.Writer) int {
	types := EmitTypes(p.U, opts.Selectors)
	if len(types) == 0 {
		fmt.Fprintln(stderr, "error: no deferred public class or interface matches")
		return 2
	}
	scratch, err := os.MkdirTemp("", "flint-skeleton-emit-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(scratch)
	p.Describer = NewDescriber(p.Repo, scratch)
	p.Log = func(m string) { fmt.Fprintln(stderr, m) }
	dropped := map[string]string{}
	places := map[string]Place{}
	var result *EmitResult
	var problems []Problem
	attempts := 6
	if opts.Oracle {
		attempts = 16
	}
	for attempt := 0; attempt < attempts; attempt++ {
		var batch []string
		for _, t := range types {
			if _, ok := dropped[t]; !ok {
				batch = append(batch, t)
			}
		}
		result, err = p.Emit(batch, scratch, nil, opts.StripPending, 16)
		if err != nil {
			panic(err)
		}
		for _, t := range result.Order {
			if _, ok := places[t]; !ok {
				places[t] = result.Items[t].Place
			}
		}
		problems = p.CompileCheck(result, scratch)
		culprits := false
		for _, pr := range problems {
			culprits = culprits || len(pr.Culprits) > 0 || len(pr.Bodies) > 0
			for _, b := range pr.Bodies {
				p.U.Bodies.Refuse(b[0], "does not compile ("+pr.Compiler+"): "+b[1])
			}
		}
		if len(problems) == 0 && opts.Oracle {
			root := p.U.Root
			if !opts.InPlace {
				root = opts.Output
			}
			if p.Oracle(result, scratch, OracleOptions{GoldenRoot: root}, p.Log) {
				continue // replays added or bodies refused: derive again
			}
			break
		}
		if len(problems) == 0 || !culprits {
			break
		}
		for _, pr := range problems {
			for _, c := range pr.Culprits {
				reason := "does not compile (" + pr.Compiler + "): " + c[1]
				if _, top := result.Items[c[0]]; !top { // R13: a nested type is left pending, not its outer type
					if p.NestedDropped == nil {
						p.NestedDropped = map[string]string{}
					}
					if _, ok := p.NestedDropped[c[0]]; !ok {
						p.NestedDropped[c[0]] = reason
					}
					continue
				}
				if _, ok := dropped[c[0]]; !ok {
					dropped[c[0]] = reason
				}
			}
		}
	}
	for k, v := range dropped {
		result.Rejected[k] = v
	}
	p.LastEmit = result
	var kept []string
	for t := range result.Rejected {
		place, ok := places[t]
		if !ok || !isFile(place.Path) {
			continue
		}
		for _, r := range mustRegions(p.Repo.Text(place.Path)) {
			if r.Type == t {
				kept = append(kept, t)
				break
			}
		}
	}
	sort.Strings(kept)
	rows := p.RowsOf(result)
	declared, openBodies, rowCount, pendingCount := 0, 0, 0, 0
	for _, d := range result.Derived {
		declared += len(d.Rows)
		openBodies += len(d.Bodies)
		pendingCount += len(d.Pending)
	}
	for _, r := range rows {
		rowCount += r.Len()
	}
	rejected := py.NewDict()
	for _, k := range sortedStringKeys(result.Rejected) {
		rejected.Set(k, result.Rejected[k])
	}
	compileErrors := []any{}
	for _, pr := range problems {
		compileErrors = append(compileErrors, pr.Module+" ("+pr.Compiler+"): "+pr.First)
	}
	keptAny := make([]any, len(kept))
	for i, k := range kept {
		keptAny[i] = k
	}
	summary := py.NewDict().Set("types", len(types)).Set("skeletons", len(result.Derived)).
		Set("modules", len(result.Files)).Set("declared", declared).Set("openBodies", openBodies).
		Set("rows", rowCount).Set("pending", pendingCount).Set("rejected", rejected).
		Set("compileErrors", compileErrors).Set("keptRegions", keptAny)
	if len(p.U.Pulled) > 0 { // transitive emission: the types the batch pulled in and emits, and why
		pulled := py.NewDict()
		for _, k := range sortedStringKeys(p.U.Pulled) {
			if result.DerivedOf(k) != nil {
				pulled.Set(k, p.U.Pulled[k])
			}
		}
		summary.Set("pulledTypes", pulled)
	}
	if p.U.Bodies != nil {
		summary.Set("translatedBodies", p.U.Bodies.Report(result.Files))
	}
	fmt.Fprintln(stdout, py.Dumps(summary, 1, false, false))
	if len(problems) > 0 {
		fmt.Fprintln(stderr, "error: the skeletons do not compile; nothing written")
		return 1
	}
	status := 0
	if opts.Oracle && opts.TV {
		root := p.U.Root
		if !opts.InPlace {
			root = opts.Output
		}
		report, tvProblems, err := p.TVEmit(result, filepath.Join(scratch, "tv"), root, p.Log)
		for _, pr := range tvProblems {
			fmt.Fprintln(stderr, "tv: "+pr)
		}
		switch {
		case err != nil:
			fmt.Fprintln(stderr, "error: tv:", err)
			status = 1
		case !report.Green():
			fmt.Fprint(stderr, report.String())
			status = 1
		default:
			fmt.Fprint(stderr, report.String())
		}
	}
	if opts.Oracle {
		if failed := p.U.Bodies.HandFailures(); len(failed) > 0 {
			// the modules are still written, without the failing replays, so the lane can fix the bodies
			fmt.Fprintln(stderr, "error: hand-written bodies disagree with Temurin: "+strings.Join(failed, ", "))
			status = 1
		}
	}
	if opts.InPlace {
		var refused []string
		for place, text := range result.Files {
			if err := os.MkdirAll(filepath.Dir(place.Path), 0o755); err != nil {
				panic(err)
			}
			if err := os.WriteFile(place.Path, []byte(text), 0o644); err != nil {
				panic(err)
			}
		}
		if status != 0 {
			fmt.Fprintln(stderr, "note: no mapping rows are written until every hand-written body passes its oracle")
		} else if !opts.StripPending {
			fmt.Fprintln(stderr, "note: a draft writes no mapping rows; emit with --strip-pending once the bodies are "+
				"written (only that output lands)")
		} else {
			repos := make([]string, 0, len(rows))
			for r := range rows {
				repos = append(repos, r)
			}
			sort.Strings(repos)
			for _, repo := range repos {
				refused = append(refused, MergeRows(filepath.Join(p.U.Root, "api", repo, "mapping.json"), rows[repo])...)
			}
		}
		if len(refused) > 0 {
			fmt.Fprintln(stderr, "warning: hand rows left alone: "+strings.Join(refused, ", "))
		}
		return status
	}
	for place, text := range result.Files {
		rel, err := filepath.Rel(p.U.Root, place.Path)
		if err != nil || strings.HasPrefix(rel, "..") {
			panic(fmt.Sprintf("ValueError: %s is not in the subpath of %s", place.Path, p.U.Root))
		}
		dest := filepath.Join(opts.Output, rel)
		if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
			panic(err)
		}
		if err := os.WriteFile(dest, []byte(text), 0o644); err != nil {
			panic(err)
		}
	}
	for repo, repoRows := range rows {
		dir := filepath.Join(opts.Output, "api", repo)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			panic(err)
		}
		text := py.Dumps(py.NewDict().Set("elements", repoRows), 1, true, false) + "\n"
		if err := os.WriteFile(filepath.Join(dir, "mapping-fragment.json"), []byte(text), 0o644); err != nil {
			panic(err)
		}
	}
	return status
}

func sortedStringKeys(m map[string]string) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

var typeSplitRe = regexp.MustCompile(`[#*]`)

// MergeRows is skeletons.merge_rows: rows written into a mapping.json, one element per line; a hand row that is
// ported or adapted is never replaced, and the refused elements are returned.
func MergeRows(path string, rows *py.Dict) []string {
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
	if start < 0 {
		panic("StopIteration: no \"elements\" line in " + path)
	}
	isElement := func(n int, line string) bool {
		return n > start && strings.HasPrefix(line, `"`) && strings.Contains(line, `":{`)
	}
	var elementLines []int
	keys := map[string]int{}
	byType := map[string][]int{}
	for n, line := range lines {
		if !isElement(n, line) {
			continue
		}
		elementLines = append(elementLines, n)
		head, _, _ := strings.Cut(line, `":{`)
		var key string
		if err := json.Unmarshal([]byte(head+`"`), &key); err != nil {
			panic(err)
		}
		keys[key] = n
	}
	for key, n := range keys {
		t := typeSplitRe.Split(key, 2)[0]
		byType[t] = append(byType[t], n)
	}
	var refused []string
	inserts := map[int][]string{}
	elements := append([]string(nil), rows.Keys()...)
	sort.Strings(elements)
	for _, element := range elements {
		row, _ := rows.Get(element)
		text := py.Quote(element) + ":" + py.Dumps(row, -1, false, true)
		if n, ok := keys[element]; ok {
			var old map[string]map[string]any
			if err := json.Unmarshal([]byte("{"+strings.TrimRight(lines[n], ",")+"}"), &old); err != nil {
				panic(err)
			}
			o := old[element]
			if (o["status"] == "ported" || o["status"] == "adapted") && !truthy(o["generated"]) {
				refused = append(refused, element)
			} else {
				lines[n] = text
			}
			continue
		}
		t, _, _ := strings.Cut(element, "#")
		anchor := elementLines[len(elementLines)-1]
		if anchors := byType[t]; len(anchors) > 0 {
			anchor = anchors[0]
			for _, a := range anchors {
				if a > anchor {
					anchor = a
				}
			}
		}
		inserts[anchor] = append(inserts[anchor], text)
	}
	var out []string
	for n, line := range lines {
		out = append(out, line)
		out = append(out, inserts[n]...)
	}
	last := -1
	for n, line := range out {
		if isElement(n, line) {
			last = n
		}
	}
	for n, line := range out {
		if isElement(n, line) {
			out[n] = strings.TrimRight(line, ",")
			if n < last {
				out[n] += ","
			}
		}
	}
	if err := os.WriteFile(path, []byte(strings.Join(out, "\n")), 0o644); err != nil {
		panic(err)
	}
	return refused
}

// ---- main ----

const usage = `usage: skeletons.py [-h] --helper HELPER --cache CACHE
                    (--compare | --render TYPE | --yield | --emit PACKAGE_OR_TYPE)
                    [--output OUTPUT] [--in-place] [--strip-pending]
                    [--predict] [--project PROJECT] [--json JSON]
                    [--only ONLY]
`

// Main runs the skeletons.py command line and returns the exit status.
func Main(args []string, root string, stdout, stderr io.Writer) (status int) {
	defer func() {
		if r := recover(); r != nil {
			if e, ok := r.(*EnvironmentProblem); ok {
				fmt.Fprintf(stderr, "Traceback (most recent call last):\nporter_gate.EnvironmentProblem: %s\n", e.Msg)
			} else {
				fmt.Fprintf(stderr, "Traceback (most recent call last):\n%v\n", r)
				if os.Getenv("FLINT_PORTER_STACK") != "" {
					stderr.Write(debug.Stack())
				}
			}
			status = 1
		}
	}()
	if len(args) > 0 && args[0] == "gate" {
		return GateMain(args[1:], root, stdout, stderr)
	}
	if len(args) > 0 && args[0] == "gate-cache" {
		return GateCacheMain(args[1:], root, stdout, stderr)
	}
	if len(args) > 0 && args[0] == "tv" {
		return TVMain(args[1:], root, stdout, stderr)
	}
	var helper, cache, render, renderEach, project, jsonPath, output string
	var emit, only, probes, newPackages, syncPackages, pipelinePackages, adopt []string
	var settle, settleReport, settleRows, commitMessage string
	pipeline, jobs := false, 0
	var compare, yield, inPlace, strip, predict, dryRun, translateBodies, bodyYield, oracle, unlock, tv bool
	var listSources, typed, irAdopt, noTransitive bool
	var jtreeDir, jtreeReport, irBodies, irJtree, irDecls string
	modes := 0
	fail := func(msg string) int {
		fmt.Fprint(stderr, usage)
		fmt.Fprintf(stderr, "skeletons.py: error: %s\n", msg)
		return 2
	}
	for i := 0; i < len(args); i++ {
		a := args[i]
		name, value, inline := strings.Cut(a, "=")
		takes := map[string]*string{"--helper": &helper, "--cache": &cache, "--render": &render,
			"--project": &project, "--json": &jsonPath, "--output": &output, "--render-each": &renderEach,
			"--settle-probes": &settle, "--audit": &settleReport, "--rows": &settleRows, "--commit": &commitMessage,
			"--jtree": &jtreeDir, "--jtree-report": &jtreeReport, "--ir-bodies": &irBodies, "--ir-jtree": &irJtree,
			"--ir-decls": &irDecls}
		multi := name == "--emit" || name == "--only" || name == "--probes" || name == "--new-packages" ||
			name == "--sync-packages" || name == "--package" || name == "--adopt"
		if ptr, ok := takes[name]; ok || multi {
			if !inline {
				if i+1 >= len(args) {
					return fail("argument " + name + ": expected one argument")
				}
				i++
				value = args[i]
			}
			switch name {
			case "--emit":
				emit = append(emit, value)
			case "--only":
				only = append(only, value)
			case "--probes":
				probes = append(probes, value)
			case "--new-packages":
				newPackages = append(newPackages, value)
			case "--sync-packages":
				syncPackages = append(syncPackages, value)
			case "--package":
				pipelinePackages = append(pipelinePackages, value)
			case "--adopt":
				adopt = append(adopt, value)
			default:
				*ptr = value
			}
			continue
		}
		switch a {
		case "--compare":
			compare = true
		case "--pipeline":
			pipeline = true
		case "--jobs=2", "--jobs=4", "--jobs=8", "--jobs=16":
			fmt.Sscanf(a, "--jobs=%d", &jobs)
		case "--yield":
			yield = true
		case "--in-place":
			inPlace = true
		case "--strip-pending":
			strip = true
		case "--predict":
			predict = true
		case "--dry-run":
			dryRun = true
		case "--translate-bodies":
			translateBodies = true
		case "--body-yield":
			bodyYield = true
		case "--oracle":
			oracle, translateBodies = true, true
		case "--unlock":
			unlock = true
		case "--tv":
			tv = true
		case "--list-sources":
			listSources = true
		case "--ir-adopt":
			irAdopt = true
		case "--typed":
			typed = true
		case "--no-transitive":
			noTransitive = true
		default:
			return fail("unrecognized arguments: " + a)
		}
	}
	// The probe modes need neither the helper nor the cache: they read and write the package tree.
	if len(probes) > 0 {
		n, err := NewRepo(root).WriteProbes(probes, stderr)
		if err != nil {
			fmt.Fprintf(stderr, "error: %v\n", err)
			return 1
		}
		fmt.Fprintf(stdout, "%d probes written\n", n)
		return 0
	}
	if len(syncPackages) > 0 {
		return SyncPackagesMain(root, SyncOptions{Packages: syncPackages, Audit: settleReport}, stdout, stderr)
	}
	if settle != "" {
		if settleReport == "" {
			return fail("--settle-probes needs --audit REPORT (jdk_link_closure.py's output)")
		}
		rows, changed, err := NewRepo(root).SettleProbes(settle, settleReport)
		if err != nil {
			fmt.Fprintf(stderr, "error: %v\n", err)
			return 1
		}
		if settleRows != "" {
			if err := os.WriteFile(settleRows, []byte(strings.Join(rows, "\n")+"\n"), 0o644); err != nil {
				panic(err)
			}
		}
		fmt.Fprintf(stdout, "%d probe records updated, %d module-record rows\n", changed, len(rows))
		return 0
	}
	for _, on := range []bool{compare, render != "", yield, len(emit) > 0 || (pipeline && len(pipelinePackages) > 0),
		renderEach != "", len(newPackages) > 0, bodyYield, len(adopt) > 0, listSources} {
		if on {
			modes++
		}
	}
	if helper == "" || cache == "" {
		return fail("the following arguments are required: --helper, --cache")
	}
	if modes != 1 {
		return fail("one of the arguments --compare --render --yield --emit is required")
	}
	if len(adopt) > 0 {
		return AdoptMain(root, helper, cache, adopt, stdout, stderr)
	}
	if compare {
		return CompareMain(root, helper, cache, only, jsonPath, stdout, stderr)
	}
	cacheAbs, err := filepath.Abs(cache)
	if err != nil {
		panic(err)
	}
	if resolved, err := filepath.EvalSymlinks(cacheAbs); err == nil {
		cacheAbs = resolved
	}
	u := NewUniverse(root, cacheAbs)
	u.Predict = predict && yield
	u.Project = project
	p := &Porter{U: u, Helper: NewHelper(helper), Repo: NewRepo(root), Transitive: !noTransitive}
	p.Repo.UseLeafImports()
	if listSources {
		return ListSources(u, stdout)
	}
	if typed && jtreeDir == "" {
		return fail("--typed needs --jtree DIR")
	}
	if jtreeDir != "" {
		abs, err := filepath.Abs(jtreeDir)
		if err != nil {
			panic(err)
		}
		u.Jtree = NewJtreeStore(abs, cacheAbs)
		u.Jtree.Typed = typed
		defer func() { u.Jtree.Log.WriteReport(jtreeReport, stderr, u.Bodies) }()
	}
	if len(newPackages) > 0 {
		return NewPackagesMain(u, p.Helper, root, NewPackagesOptions{Prefixes: newPackages, DryRun: dryRun}, stdout,
			stderr)
	}
	if translateBodies || bodyYield {
		u.Bodies = NewBodyTranslator(helper)
		u.Bodies.DeclaredKind = func(module string) string {
			places := p.Index()[module]
			if len(places) == 0 {
				return ""
			}
			return p.Repo.Text(places[0].Path)
		}
		if !u.Bodies.Supported() {
			fmt.Fprintln(stderr, "error: the helper has no --bodies mode; rebuild tools/port-spring")
			return 2
		}
	}
	if bodyYield {
		if unlock {
			u.Bodies.Unlock, u.Bodies.UnlockOther = map[string][]string{}, map[string]string{}
		}
		return p.BodyYield(project, jsonPath, stdout)
	}
	if tv && !oracle {
		return fail("--tv needs --oracle")
	}
	if len(emit) > 0 {
		if !pipeline && (output != "") == inPlace {
			return fail("--emit needs exactly one of --output DIR and --in-place")
		}
		if output != "" {
			if _, err := os.Stat(output); err == nil {
				return fail(output + " exists; the output directory must be new")
			}
		}
		if irJtree == "" {
			irJtree = jtreeDir
		}
		if irAdopt {
			// ADR-037 Phase B: an IR-only body lands only oracle-verified, from the porter gate's corpus (the gate
			// regenerates committed regions with the same adoption)
			if !oracle {
				return fail("--ir-adopt needs --oracle: a body only the IR lowers lands oracle-verified")
			}
			if jtreeDir == "" || !typed || irJtree != jtreeDir {
				return fail("--ir-adopt needs --jtree DIR --typed, the corpus the porter gate regenerates with " +
					"(tools/porter/jtree_corpus.py --cached .flint/cache/jtree)")
			}
		}
		if pipeline {
			if irAdopt {
				cmp, err := NewIRBodies(root, irJtree)
				if err != nil {
					fmt.Fprintf(stderr, "error: %v\n", err)
					return 1
				}
				cmp.Adopt = true
				cmp.Declare = func() (ir.DeclInputs, int) { return NewPorterInputs(p, p.EmitState), p.EmitSerial }
				u.Bodies.IR = cmp
				if irBodies != "" {
					defer func() {
						if err := cmp.Write(irBodies, nil); err != nil {
							fmt.Fprintf(stderr, "error: %v\n", err)
						}
					}()
				}
			}
			return p.Pipeline(PipelineOptions{Selectors: emit, Packages: pipelinePackages, Jobs: jobs, Oracle: oracle,
				TV: tv, Commit: commitMessage}, stdout, stderr)
		}
		var declsDone func(*ir.State) // the body comparison's second lowering, with the IR's declaration facts
		if irDecls != "" {
			// B3's superset check: the IR's declaration passes over the emit's final batch, compared with its
			// derivations
			if irJtree == "" {
				return fail("--ir-decls needs --ir-jtree DIR (or --jtree DIR)")
			}
			defer func() {
				rep, st, err := p.WriteDeclsCheck(irJtree, irDecls)
				if err != nil {
					fmt.Fprintf(stderr, "error: %v\n", err)
					return
				}
				fmt.Fprintf(stderr, "ir-decls: %d types (%d declared by the IR), heads %d/%d same (%d differ, %d "+
					"missing, %d decision 4), rows %d/%d same (%d differ, %d missing), %d added\n", rep.Types,
					rep.IRDeclared, rep.HeadsSame, rep.Heads, rep.HeadsDiffer, rep.HeadsMissing, rep.Expected,
					rep.RowsSame, rep.Rows, rep.RowsDiffer, rep.RowsMissing, rep.IRAdded)
				if declsDone != nil {
					declsDone(st)
				}
				// the body passes over the declared corpus, with the IR's invariants checked after each
				start := time.Now()
				_, err = ir.Default().Run(st, ir.Options{Passes: []string{ir.DesugarName, ir.ConvertName,
					ir.OperatorsName, ir.CallsName, ir.NullsName, ir.ArraysName, ir.ControlName, ir.OrderName, ir.PendingName,
					ir.AttrsName},
					Initial: []string{"jtree", "fir",
						"world", "decls"}, Verify: true})
				if err != nil {
					fmt.Fprintf(stderr, "ir-pipeline: %v\n", err)
					return
				}
				fmt.Fprintf(stderr, "ir-pipeline: declarations and bodies lowered, invariants hold (%.1f s)\n",
					time.Since(start).Seconds())
			}()
		}
		if irBodies != "" || irAdopt {
			// B4's comparison: every body the translator considers is also lowered through the FIR body passes
			if irJtree == "" || u.Bodies == nil {
				return fail("--ir-bodies needs --translate-bodies and --ir-jtree DIR (or --jtree DIR)")
			}
			cmp, err := NewIRBodies(root, irJtree)
			if err != nil {
				fmt.Fprintf(stderr, "error: %v\n", err)
				return 1
			}
			cmp.Adopt = irAdopt
			if irDecls != "" || irAdopt {
				// B3 + B5: each candidate is lowered again with the IR's declaration facts, the pass's batch declared
				// (adoption takes that lowering, as the gate does)
				cmp.Declare = func() (ir.DeclInputs, int) {
					return NewPorterInputs(p, p.EmitState), p.EmitSerial
				}
			}
			u.Bodies.IR = cmp
			status := p.EmitMain(EmitOptions{Selectors: emit, Output: output, InPlace: inPlace, StripPending: strip,
				Oracle: oracle, TV: tv}, stdout, stderr)
			var emitted map[string]*IRBodyResult
			if output != "" {
				if emitted, err = Emitted(output); err != nil {
					fmt.Fprintf(stderr, "error: %v\n", err)
					return 1
				}
			}
			if irBodies == "" {
				return status
			}
			if irDecls != "" {
				// written once the declaration passes ran (WriteDeclsCheck, deferred above)
				declsDone = func(st *ir.State) {
					if err := cmp.Write(irBodies, emitted); err != nil {
						fmt.Fprintf(stderr, "error: %v\n", err)
					}
				}
				return status
			}
			if err := cmp.Write(irBodies, emitted); err != nil {
				fmt.Fprintf(stderr, "error: %v\n", err)
				return 1
			}
			return status
		}
		return p.EmitMain(EmitOptions{Selectors: emit, Output: output, InPlace: inPlace, StripPending: strip,
			Oracle: oracle, TV: tv}, stdout, stderr)
	}
	if pipeline {
		return p.Pipeline(PipelineOptions{Packages: pipelinePackages, Jobs: jobs, Commit: commitMessage}, stdout, stderr)
	}
	if render != "" {
		return p.RenderType(render, stdout, stderr)
	}
	if renderEach != "" {
		return p.RenderEach(renderEach, stdout)
	}
	result := p.YieldReport()
	if jsonPath != "" {
		if err := os.MkdirAll(filepath.Dir(jsonPath), 0o755); err != nil {
			panic(err)
		}
		if err := os.WriteFile(jsonPath, []byte(py.Dumps(result, 1, true, false)+"\n"), 0o644); err != nil {
			panic(err)
		}
	}
	fmt.Fprintln(stdout, py.Dumps(result, 1, false, false))
	return 0
}
