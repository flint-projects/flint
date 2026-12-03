// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"

	"flint/tools/porter/internal/py"
)

// Gate (a), (b) and (d) for the type-row shapes `flint port-spring` translates (annotations, enums, marker
// interfaces, constant holders, message-forwarding exceptions): porter_gate.port ... reproduce.

// PortOutput is `flint port-spring --json`'s reply.
type PortOutput struct {
	OK          bool   `json:"ok"`
	Source      string `json:"source"`
	Mapping     string `json:"mapping"`
	Shape       string `json:"shape"`
	Porter      string `json:"porter"`
	Diagnostics []struct {
		Message string `json:"message"`
	} `json:"diagnostics"`
}

// Port is porter_gate.port: one `flint port-spring` run, its stdout.
func (g *Gate) Port(job GateJob, env []string, replace bool) []byte {
	args := []string{"port-spring", "--project", job.Project, "--tag", job.Tag, "--type", job.Type,
		"--module", job.Module, "--cache", g.Cache, "--helper", g.Helper, "--json"}
	if replace {
		args = append(args, "--replace-ported")
	}
	if env == nil {
		env = os.Environ()
	}
	// flint's GC static-data audit aborts about one run in a thousand here; keeping the static roots untrimmed is
	// the remedy gc.md section 3c gives, and it doesn't change the output.
	env = append(append([]string(nil), env...), "FLINT_GC_STATIC_TRIM=0")
	cmd := exec.Command(g.Flint, args...)
	cmd.Dir, cmd.Env = g.Repo.Root, env
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err := cmd.Run()
	if py.Strip(stdout.String()) == "" {
		code := 0
		if e, ok := err.(*exec.ExitError); ok {
			code = e.ExitCode()
		}
		panic(&EnvironmentProblem{fmt.Sprintf("port-spring exited %d with no JSON for %s: %s", code, job.Type,
			py.Tail(strings.ToValidUTF8(stderr.String(), "�"), 600))})
	}
	return stdout.Bytes()
}

// ParsePort is porter_gate.parse_port: the reply, and its first diagnostic when it was refused.
func ParsePort(stdout []byte) (*PortOutput, string) {
	var out PortOutput
	if err := json.Unmarshal(stdout, &out); err != nil {
		panic(&EnvironmentProblem{fmt.Sprintf("port-spring did not reply with JSON: %q", py.Head(string(stdout), 200))})
	}
	if out.OK {
		return &out, ""
	}
	message := "no diagnostic"
	if len(out.Diagnostics) > 0 {
		message = out.Diagnostics[0].Message
	}
	if strings.Contains(message, "checksum stamp") || strings.Contains(message, "cannot run") {
		panic(&EnvironmentProblem{message})
	}
	return &out, message
}

// PortAll is porter_gate.port_all, with g.Jobs runs at a time: {type: stdout}.
func (g *Gate) PortAll(jobs []GateJob, env []string) map[string][]byte {
	out := make([][]byte, len(jobs))
	g.limited(g.Jobs, len(jobs), func(i int) { out[i] = g.Port(jobs[i], env, false) })
	found := map[string][]byte{}
	for i, j := range jobs {
		found[j.Type] = out[i]
	}
	return found
}

var (
	normaliseJava     = py.Anchored(`\S+\.java: `)
	normaliseType     = py.Anchored(`[\w.$]+: `)
	normaliseConflict = py.Re(`mapping conflict at .*`)
	normaliseTail     = py.Re(`(: [^:]{40,})$`)
	conflictHead      = py.Re(`^(?s:.*?)mapping conflict`)
)

// Normalise is porter_gate.normalise: a rejection reason without its file, type and detail.
func Normalise(message string) string {
	message = normaliseJava.ReplaceAllString(message, "")
	message = normaliseType.ReplaceAllString(message, "")
	message = normaliseConflict.ReplaceAllString(message, "mapping conflict")
	return py.Head(normaliseTail.ReplaceAllString(message, ""), 120)
}

// secondEnv is the second run's environment: another locale and time zone.
func secondEnv() []string {
	return append(os.Environ(), "TZ=Pacific/Chatham", "LANG=tr_TR.UTF-8", "LC_ALL=tr_TR.UTF-8")
}

// SecondRun is gate (a)'s second port-spring run: the corpus in reverse order under another locale and time zone.
func (g *Gate) SecondRun(jobs []GateJob) map[string][]byte {
	reversed := make([]GateJob, len(jobs))
	for i, j := range jobs {
		reversed[len(jobs)-1-i] = j
	}
	return g.PortAll(reversed, secondEnv())
}

// PortTwice is the first run (PortAll) and the second (SecondRun), each port its own `flint port-spring` process,
// on one pool of 2*Jobs slots, the 2*Jobs runs at a time the two runs had side by side. The first run's ports are
// started first, so it finishes early; then(first) runs as soon as it has, while the second run goes on. A panic
// is re-raised once every port and then have stopped; then is skipped when a first-run port panicked.
func (g *Gate) PortTwice(jobs []GateJob, then func(first map[string][]byte)) (first, second map[string][]byte) {
	n := len(jobs)
	env := secondEnv()
	out := make([][]byte, 2*n)
	tasks := make(chan int)
	var mu sync.Mutex
	var panicked any
	catch := func() {
		if r := recover(); r != nil {
			mu.Lock()
			if panicked == nil {
				panicked = r
			}
			mu.Unlock()
		}
	}
	var firstDone, all sync.WaitGroup
	firstDone.Add(n)
	workers := 2 * g.Jobs
	if workers < 1 {
		workers = 1
	}
	for w := 0; w < workers; w++ {
		all.Add(1)
		go func() {
			defer all.Done()
			for i := range tasks {
				func() {
					defer catch()
					if i < n {
						defer firstDone.Done()
						out[i] = g.Port(jobs[i], nil, false)
						return
					}
					out[i] = g.Port(jobs[2*n-1-i], env, false) // the corpus in reverse order
				}()
			}
		}()
	}
	go func() {
		for i := 0; i < 2*n; i++ {
			tasks <- i
		}
		close(tasks)
	}()
	firstDone.Wait()
	first, second = map[string][]byte{}, map[string][]byte{}
	for i, j := range jobs {
		first[j.Type] = out[i]
	}
	mu.Lock()
	failed := panicked != nil
	mu.Unlock()
	if !failed {
		func() {
			defer catch()
			then(first)
		}()
	}
	all.Wait()
	if panicked != nil {
		panic(panicked)
	}
	for k := 0; k < n; k++ {
		second[jobs[n-1-k].Type] = out[n+k]
	}
	return first, second
}

// Determinism is gate (a) for port-spring: the two runs' outputs must be byte-identical.
func (g *Gate) Determinism(jobs []GateJob, first, second map[string][]byte) []string {
	var failures []string
	for _, j := range jobs {
		if s, ok := second[j.Type]; !ok || !bytes.Equal(first[j.Type], s) {
			failures = append(failures, j.Type+": port-spring output differs between two runs")
		}
	}
	return failures
}

// Regenerate is porter_gate.regenerate: every committed port-spring region ported again at its recorded request.
func (g *Gate) Regenerate(found []FoundRegion, modules map[string]string) []string {
	failures := make([]string, len(found))
	g.limited(g.Jobs, len(found), func(i int) {
		f := found[i]
		project, tag, _ := strings.Cut(f.Upstream, "@")
		module, ok := modules[f.Type]
		if !ok || module == "" {
			module = modules[filepath.Join(g.Repo.Root, f.Rel)]
		}
		if module == "" {
			failures[i] = fmt.Sprintf("%s:%d: no module declaration to regenerate %s into", f.Rel, f.Line, f.Type)
			return
		}
		output, problem := ParsePort(g.Port(GateJob{Project: project, Tag: tag, Type: f.Type, Module: module}, nil, true))
		if problem != "" {
			failures[i] = fmt.Sprintf("%s:%d: %s no longer ports: %s", f.Rel, f.Line, f.Type, problem)
			return
		}
		again, err := Regions(output.Source)
		if err != nil {
			panic(err)
		}
		if len(again) != 1 || again[0].Version != f.Version || DigestText(again[0].Body) != DigestText(f.Body) {
			failures[i] = fmt.Sprintf("%s:%d: regenerating %s with %s differs from the committed region; regenerate "+
				"it in the same commit as the porter change", f.Rel, f.Line, f.Type, output.Porter)
		}
	})
	var out []string
	for _, f := range failures {
		if f != "" {
			out = append(out, f)
		}
	}
	return out
}

// Reproduce is porter_gate.reproduce: per type, reproduced, rejected (with reason) or diverged (kind and reason).
func (g *Gate) Reproduce(jobs []GateJob, outputs map[string][]byte, scratch string) *Results {
	results := NewResults()
	accepted := map[string]*PortOutput{}
	var conflicts []int
	for i, job := range jobs {
		output, problem := ParsePort(outputs[job.Type])
		switch {
		case problem != "" && strings.Contains(problem, "mapping conflict"):
			conflicts = append(conflicts, i)
		case problem != "":
			results.Set(job.Type, &Result{Result: "rejected", Reason: Normalise(problem)})
		default:
			accepted[job.Type] = output
			var mapping struct {
				Elements map[string]any `json:"elements"`
			}
			if err := json.Unmarshal([]byte(output.Mapping), &mapping); err != nil {
				panic(err)
			}
			if len(mapping.Elements) > 0 {
				extra := make([]string, 0, len(mapping.Elements))
				for k := range mapping.Elements {
					extra = append(extra, k)
				}
				sort.Strings(extra)
				results.Set(job.Type, &Result{Result: "diverged", Shape: output.Shape, Kind: "mapping",
					Reason: py.Head("proposes rows the hand port leaves deferred: "+strings.Join(extra, ", "), 300)})
			} else {
				results.Set(job.Type, &Result{Result: "reproduced", Shape: output.Shape})
			}
		}
	}
	// A mapping conflict: port again replacing the hand rows, to compare the declaration anyway.
	replaced := make([][]byte, len(conflicts))
	g.limited(g.Jobs, len(conflicts), func(k int) { replaced[k] = g.Port(jobs[conflicts[k]], nil, true) })
	for k, i := range conflicts {
		job := jobs[i]
		_, problem := ParsePort(outputs[job.Type])
		output, again := ParsePort(replaced[k])
		if again != "" {
			results.Set(job.Type, &Result{Result: "rejected", Reason: Normalise(again)})
			continue
		}
		accepted[job.Type] = output
		results.Set(job.Type, &Result{Result: "diverged", Shape: output.Shape, Kind: "mapping",
			Reason: py.Head(conflictHead.ReplaceAllString(problem, "mapping conflict"), 400)})
	}

	index := g.P.Index()
	packages := map[string][]GateJob{}
	names := map[string]Spans{}
	bodies := map[string]string{}
	for _, job := range jobs {
		output, ok := accepted[job.Type]
		if !ok {
			continue
		}
		body, err := GeneratedBody(output.Source)
		var spans Spans
		if err == nil {
			spans, err = Declarations(body)
		}
		if err != nil {
			results.Diverge(job.Type, "api", "unreadable generated region: "+err.Error())
			continue
		}
		names[job.Type], bodies[job.Type] = spans, body
		var owners []string
		for _, place := range index[job.Module] {
			owners = append(owners, g.Repo.PackageOf(place.Path))
		}
		if len(owners) == 0 || has(owners, "") {
			results.Diverge(job.Type, "api", "no registered package declares the hand module "+job.Module)
			continue
		}
		packages[owners[0]] = append(packages[owners[0]], job)
	}
	pkgs := make([]string, 0, len(packages))
	for p := range packages {
		pkgs = append(pkgs, p)
	}
	sort.Strings(pkgs)
	spliced := make([][]SplicedFile, len(pkgs))
	parallel(len(pkgs), func(i int) {
		spliced[i] = g.reproducePackage(pkgs[i], packages[pkgs[i]], names, bodies, results, index, scratch)
	})
	if g.Tests {
		var files []SplicedFile
		for _, s := range spliced {
			files = append(files, s...)
		}
		if len(files) > 0 {
			g.RunTests(files, results, filepath.Join(scratch, "tests"))
		}
	}
	return results
}

func (g *Gate) reproducePackage(pkg string, group []GateJob, names map[string]Spans, bodies map[string]string,
	results *Results, index Index, scratch string) []SplicedFile {
	roots := g.Repo.ImportPaths(pkg)
	symbols := map[string][]string{}
	all := map[string]bool{}
	for _, job := range group {
		for _, s := range names[job.Type] {
			symbols[job.Type] = append(symbols[job.Type], job.Module+"."+s.Name)
			all[job.Module+"."+s.Name] = true
		}
	}
	declaring := g.Locator.Locate(roots, sortedKeys(all))
	type change struct {
		job  GateJob
		name string
	}
	var targets []*Place
	edits := map[Place][]change{}
	var outside []change
	inRoots := func(root string) bool { return has(roots, root) }
	for _, job := range group {
		var missing []string
		for _, s := range symbols[job.Type] {
			if _, ok := declaring[s]; !ok {
				missing = append(missing, s)
			}
		}
		if len(missing) > 0 {
			results.Diverge(job.Type, "api", "the hand port declares no "+strings.Join(missing, ", "))
			continue
		}
		for _, s := range symbols[job.Type] {
			var file *Place
			for _, place := range index[declaring[s]] {
				if inRoots(place.Root) {
					p := place
					file = &p
					break
				}
			}
			c := change{job, lastPart(s)}
			if file == nil {
				if outside == nil {
					targets = append(targets, nil)
				}
				outside = append(outside, c)
				continue
			}
			if _, ok := edits[*file]; !ok {
				targets = append(targets, file)
			}
			edits[*file] = append(edits[*file], c)
		}
	}
	overlay := filepath.Join(scratch, "overlay", pkg)
	var compared []string
	var files []SplicedFile
	for _, target := range targets {
		if target == nil {
			for _, c := range outside {
				results.Diverge(c.job.Type, "api", "the declaring module is outside the package's import paths")
			}
			continue
		}
		text := g.Repo.Text(target.Path)
		var keys []string
		for _, c := range edits[*target] {
			span, _ := names[c.job.Type].Get(c.name)
			body := bodies[c.job.Type]
			next, err := SpliceOne(text, c.name, body[span.Start:span.End])
			if err != nil {
				rel, _ := filepath.Rel(g.Repo.Root, target.Path)
				results.Diverge(c.job.Type, "api", fmt.Sprintf("cannot splice into %s: %v", rel, err))
				continue
			}
			text = next
		}
		rel, err := filepath.Rel(target.Root, target.Path)
		if err != nil {
			panic(err)
		}
		writeText(filepath.Join(overlay, rel), text)
		for _, c := range edits[*target] {
			keys = append(keys, c.job.Type)
			if results.Get(c.job.Type).Result != "rejected" {
				compared = append(compared, c.job.Type)
			}
		}
		files = append(files, SplicedFile{target.Path, text, keys})
	}
	var live []GateJob
	every := map[string]bool{}
	for _, job := range group {
		if has(compared, job.Type) {
			live = append(live, job)
			for _, s := range symbols[job.Type] {
				every[s] = true
			}
		}
	}
	if len(every) == 0 {
		return files
	}
	wanted := sortedKeys(every)
	type described struct {
		hand, generated map[string]string
		problem         error
	}
	out := make([]described, len(Compilers))
	parallel(len(Compilers)*2, func(i int) {
		compiler := Compilers[i/2]
		if i%2 == 0 {
			hand, err := gateDescribe(g.P.Describer, compiler, "", "", roots, wanted)
			if err != nil {
				panic(&EnvironmentProblem{fmt.Sprintf(":%s does not compile on %s without any splice: %v", pkg,
					compiler, err)})
			}
			out[i/2].hand = hand
		} else {
			out[i/2].generated, out[i/2].problem = gateDescribe(g.P.Describer, compiler, overlay, overlay, roots, wanted)
		}
	})
	for ci, compiler := range Compilers {
		d := out[ci]
		if d.problem != nil {
			for _, job := range live {
				results.Diverge(job.Type, "api", fmt.Sprintf("%s: the spliced :%s does not compile: %s", compiler, pkg,
					py.Head(d.problem.Error(), 600)))
			}
			continue
		}
		for _, job := range live {
			for _, s := range symbols[job.Type] {
				if d.hand[s] != d.generated[s] {
					results.Diverge(job.Type, "api", fmt.Sprintf("%s: %s: %s", compiler, s,
						FirstDifference(d.hand[s], d.generated[s])))
					break
				}
			}
		}
	}
	return files
}

func writeText(path, text string) {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		panic(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		panic(err)
	}
}

// limited runs f(0..n-1) with at most k goroutines; a panic is re-raised once all have stopped.
func (g *Gate) limited(k, n int, f func(int)) {
	if k < 1 {
		k = 1
	}
	sem := make(chan struct{}, k)
	var wg sync.WaitGroup
	var once sync.Once
	var panicked any
	for i := 0; i < n; i++ {
		wg.Add(1)
		sem <- struct{}{}
		go func(i int) {
			defer func() {
				if r := recover(); r != nil {
					once.Do(func() { panicked = r })
				}
				<-sem
				wg.Done()
			}()
			f(i)
		}(i)
	}
	wg.Wait()
	if panicked != nil {
		panic(panicked)
	}
}

// roundTo is Python's round(x, digits) for the rates the report gives.
func roundTo(x float64, digits int) float64 {
	v, err := strconv.ParseFloat(strconv.FormatFloat(x, 'f', digits, 64), 64)
	if err != nil {
		panic(err)
	}
	return v
}

// ---- summary ----

// Summarise is porter_gate.summarise: per Java kind and per shape counts, and the rejections.
func Summarise(jobs []GateJob, results *Results) *py.Dict {
	kinds := map[string]*py.Counter{}
	shapes := map[string]*py.Counter{}
	rejections := map[string]*py.Counter{}
	counter := func(m map[string]*py.Counter, k string) *py.Counter {
		if m[k] == nil {
			m[k] = py.NewCounter()
		}
		return m[k]
	}
	for _, job := range jobs {
		r := results.Get(job.Type)
		counter(kinds, job.Kind).Add("hand_ported", 1)
		counter(kinds, job.Kind).Add("hand_ported_elements", job.Rows)
		if r.Result == "rejected" {
			counter(rejections, job.Kind).Add(r.Reason, 1)
			continue
		}
		counter(kinds, job.Kind).Add("accepted", 1)
		counter(shapes, r.Shape).Add("accepted", 1)
		if r.Result == "reproduced" {
			counter(kinds, job.Kind).Add("reproduced", 1)
			counter(kinds, job.Kind).Add("reproduced_elements", job.Rows)
			counter(shapes, r.Shape).Add("reproduced", 1)
			counter(shapes, r.Shape).Add("reproduced_elements", job.Rows)
		} else {
			counter(shapes, r.Shape).Add("diverged", 1)
		}
	}
	rated := func(c *py.Counter, denominator string) *py.Dict {
		out := py.NewDict()
		d := c.Dict()
		keys := append([]string(nil), d.Keys()...)
		sort.Strings(keys)
		for _, k := range keys {
			v, _ := d.Get(k)
			out.Set(k, v)
		}
		rate := 0.0
		if c.Get(denominator) > 0 {
			rate = roundTo(float64(c.Get("reproduced"))/float64(c.Get(denominator)), 4)
		}
		return out.Set("rate", rate)
	}
	k := py.NewDict()
	for _, name := range sortedCounterKeys(kinds) {
		k.Set(name, rated(kinds[name], "hand_ported"))
	}
	s := py.NewDict()
	for _, name := range sortedCounterKeys(shapes) {
		s.Set(name, rated(shapes[name], "accepted"))
	}
	r := py.NewDict()
	for _, name := range sortedCounterKeys(rejections) {
		r.Set(name, rejections[name].MostCommon(-1))
	}
	return py.NewDict().Set("kinds", k).Set("shapes", s).Set("rejections", r)
}

func sortedCounterKeys(m map[string]*py.Counter) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
