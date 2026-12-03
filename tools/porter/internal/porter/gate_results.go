// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"

	"flint/tools/porter/internal/py"
)

// The gate's shared pieces: per-element results, the corpus of hand-ported types, the describe and locate probes as
// porter_gate.py runs them, and the owning packages' unit tests against a spliced tree.

// Result is one type's or element's outcome, shaped like the Python gate's result dicts.
type Result struct {
	Result         string    `json:"result"`
	Shape          string    `json:"shape,omitempty"`
	Kind           string    `json:"kind,omitempty"`
	Reason         string    `json:"reason,omitempty"`
	Blocked        string    `json:"blocked,omitempty"`
	HandAttributes *[]string `json:"handAttributes,omitempty"`
	Hand           *string   `json:"hand,omitempty"`
	HandNone       bool      `json:"-"` // an "extra" element with no hand row (Python's None)
}

// Results are one shape's outcomes by type id or element id; safe for concurrent use.
type Results struct {
	mu sync.Mutex
	m  map[string]*Result
}

// NewResults makes an empty result set.
func NewResults() *Results { return &Results{m: map[string]*Result{}} }

// Get is the result of a key, or nil.
func (r *Results) Get(key string) *Result {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.m[key]
}

// Set replaces a key's result.
func (r *Results) Set(key string, value *Result) {
	r.mu.Lock()
	r.m[key] = value
	r.mu.Unlock()
}

// Delete removes a key.
func (r *Results) Delete(key string) {
	r.mu.Lock()
	delete(r.m, key)
	r.mu.Unlock()
}

// SetHandAttributes records the hand member's attributes on a key's result.
func (r *Results) SetHandAttributes(key string, attrs []string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if cur := r.m[key]; cur != nil {
		a := append([]string{}, attrs...)
		cur.HandAttributes = &a
	}
}

// Map is the results as a plain map (not to be used concurrently with writes).
func (r *Results) Map() map[string]*Result { return r.m }

// Keys are the sorted keys.
func (r *Results) Keys() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make([]string, 0, len(r.m))
	for k := range r.m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

func hasKind(kinds, kind string) bool {
	for _, k := range strings.Split(kinds, "+") {
		if k == kind {
			return true
		}
	}
	return false
}

// Diverge is porter_gate.diverge: a reproduced result becomes diverged (keeping its shape); a diverged one gains
// a new kind and its reason; anything else is left alone.
func (r *Results) Diverge(key, kind, reason string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	current := r.m[key]
	if current == nil {
		panic("KeyError: " + key)
	}
	switch {
	case current.Result == "reproduced":
		r.m[key] = &Result{Result: "diverged", Shape: current.Shape, Kind: kind, Reason: reason}
	case current.Result == "diverged" && !hasKind(current.Kind, kind):
		current.Kind += "+" + kind
		current.Reason += " | " + reason
	}
}

// DivergeNew is accessors.diverge: like Diverge, but a missing result becomes diverged too.
func (r *Results) DivergeNew(key, kind, reason string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	current := r.m[key]
	switch {
	case current == nil || current.Result == "reproduced":
		r.m[key] = &Result{Result: "diverged", Kind: kind, Reason: reason}
	case current.Result == "diverged" && !hasKind(current.Kind, kind):
		current.Kind += "+" + kind
		current.Reason += " | " + reason
	}
}

// ---- the corpus ----

// GateJob is one hand-ported public top-level type the gate offers to the porter (porter_gate.corpus).
type GateJob struct {
	Project, Tag, Type, Kind, Module, Symbol string
	Rows                                     int
}

// GateCorpus is porter_gate.corpus: every public top-level type whose exact type row is ported or adapted with a D
// symbol by hand (a row with porter provenance is the porter's own output).
func GateCorpus(u *Universe, only map[string]bool) []GateJob {
	var jobs []GateJob
	for _, m := range u.Manifests {
		pin := u.Pin(m.Project, m.Version)
		if pin == nil || pin.Repo == nil || u.Classifiers[*pin.Repo] == nil || truthy(pin.SignaturesOnly) {
			continue
		}
		c := u.Classifiers[*pin.Repo]
		for _, t := range m.Types {
			if str(t.Visibility) != "public" || t.Kind == "record" || (only != nil && !only[t.ID]) {
				continue
			}
			key, row := c.Classify(t.ID)
			if row == nil || key != t.ID || (row.Status != "ported" && row.Status != "adapted") || truthy(row.Generated) {
				continue
			}
			symbol := row.DName()
			if symbol == "" || !strings.Contains(symbol, ".") {
				continue
			}
			rows := 1
			for _, member := range t.Members {
				sig := member.Name
				if member.Signature != nil {
					sig = *member.Signature
				}
				if _, hit := c.Classify(t.ID + "#" + sig); hit != nil && (hit.Status == "ported" || hit.Status == "adapted") {
					rows++
				}
			}
			jobs = append(jobs, GateJob{m.Project, m.Version, t.ID, t.Kind, headPart(symbol), symbol, rows})
		}
	}
	return jobs
}

// ---- probes ----

// gateDescribe is porter_gate.describe: Describe with the error cut to the last 1500 characters of the stripped
// diagnostics.
func gateDescribe(d *Describer, compiler, overlay, key string, roots, symbols []string) (map[string]string, error) {
	found, err := d.Describe(compiler, overlay, key, roots, symbols)
	if err != nil {
		return nil, fmt.Errorf("%s", py.Tail(py.Strip(err.Error()), 1500))
	}
	return found, nil
}

var locateRe = regexp.MustCompile(`PORTER-LOCATE (` + py.NS + `+) (` + py.NS + `+)`)

// Locator runs porter_gate.locate's probe: the module that declares each mapped symbol.
type Locator struct {
	Repo    *Repo
	Scratch string
	Cache   *ResultCache // see Describer.Cache
	mu      sync.Mutex
	n       int
}

func (l *Locator) probe(roots, batch []string) (bool, map[string]string) {
	l.mu.Lock()
	l.n++
	dir := filepath.Join(l.Scratch, fmt.Sprintf("locate-%d", l.n))
	l.mu.Unlock()
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	defer os.RemoveAll(dir)
	path := filepath.Join(dir, "porter_locate.d")
	lines := []string{"module porter_locate;", "import std.traits : moduleName;"}
	modules := map[string]bool{}
	for _, s := range batch {
		modules[headPart(s)] = true
	}
	for _, m := range sortedKeys(modules) {
		lines = append(lines, "static import "+m+";")
	}
	for _, s := range batch {
		lines = append(lines, `pragma(msg, "PORTER-LOCATE `+s+` " ~ moduleName!(`+s+`));`)
	}
	if err := os.WriteFile(path, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		panic(err)
	}
	args := []string{"-o-", "-d", "-preview=dip1000"}
	for _, r := range roots {
		args = append(args, "-I"+r)
	}
	args = append(args, "-I"+filepath.Join(l.Repo.Root, "tools", "port-spring", "gate"), path)
	run, err := l.Cache.Probe("dmd", args, dir, CompilerEnv(), dir)
	if err != nil {
		panic(&EnvironmentProblem{fmt.Sprintf("cannot run dmd: %v", err)})
	}
	found := map[string]string{}
	for _, m := range locateRe.FindAllStringSubmatch(py.Universal(string(run.Stderr)+string(run.Stdout)), -1) {
		found[m[1]] = m[2]
	}
	return !run.Failed, found
}

// Locate is porter_gate.locate: {symbol: declaring module}; one probe, then one per symbol when that fails.
func (l *Locator) Locate(roots, symbols []string) map[string]string {
	ok, found := l.probe(roots, symbols)
	if ok {
		return found
	}
	each := make([]map[string]string, len(symbols))
	parallel(len(symbols), func(i int) { _, each[i] = l.probe(roots, symbols[i:i+1]) })
	found = map[string]string{}
	for _, f := range each {
		for k, v := range f {
			found[k] = v
		}
	}
	return found
}

// ---- package tests ----

// trackedFiles is `git ls-files`, read once.
func (g *Gate) trackedFiles() []string {
	g.trackedOnce.Do(func() {
		out, err := exec.Command("git", "-C", g.Repo.Root, "ls-files", "-z").Output()
		if err != nil {
			panic(err)
		}
		for _, rel := range strings.Split(string(out), "\x00") {
			if rel != "" {
				g.tracked = append(g.tracked, rel)
			}
		}
	})
	return g.tracked
}

// HardlinkTree is porter_gate.hardlink_tree: the tracked regular files hard-linked under destination, and .native
// as a symlink.
func (g *Gate) HardlinkTree(destination string) {
	r := g.Repo
	made := map[string]bool{}
	for _, rel := range g.trackedFiles() {
		source := filepath.Join(r.Root, rel)
		st, err := os.Lstat(source)
		if err != nil || !st.Mode().IsRegular() {
			continue
		}
		target := filepath.Join(destination, rel)
		if dir := filepath.Dir(target); !made[dir] {
			if err := os.MkdirAll(dir, 0o755); err != nil {
				panic(err)
			}
			made[dir] = true
		}
		if err := os.Link(source, target); err != nil {
			panic(err)
		}
	}
	native := filepath.Join(r.Root, ".native")
	if _, err := os.Stat(native); err == nil {
		resolved, err := filepath.EvalSymlinks(native)
		if err != nil {
			panic(err)
		}
		if err := os.Symlink(resolved, filepath.Join(destination, ".native")); err != nil {
			panic(err)
		}
	}
}

// RunPackageTests is porter_gate.run_package_tests: `dub test :<package>` in a tree, and the log's last 1500
// characters.
func RunPackageTests(tree, pkg, compiler string) (bool, string) {
	ok, log := runPackageTestsRaw(tree, pkg, compiler)
	return ok, py.Tail(py.Universal(log), 1500)
}

// runPackageTestsRaw is RunPackageTests with the whole log.
func runPackageTestsRaw(tree, pkg, compiler string) (bool, string) {
	env := append(CompilerEnv(), "DUB_HOME="+filepath.Join(tree, ".dub-home", compiler))
	cmd := exec.Command("dub", "test", ":"+pkg, "--compiler="+compiler, "--build=unittest", "--force")
	cmd.Dir, cmd.Env = tree, env
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err := cmd.Run()
	if err != nil {
		if _, ok := err.(*exec.ExitError); !ok {
			panic(&EnvironmentProblem{fmt.Sprintf("cannot run dub: %v", err)})
		}
	}
	return err == nil, stdout.String() + stderr.String()
}

// SplicedFile is one hand module with its splices, and the keys of the results its splices count for.
type SplicedFile struct {
	Path, Text string
	Keys       []string
}

// testRun is one (package, compiler) run against a tree.
type testRun struct {
	pkg, compiler string
	ok            bool
	log           string
}

// testMemo is one test run shared within a gate run: the same tree, package and compiler run once.
type testMemo struct {
	once sync.Once
	ok   bool
	log  string // the whole log
	tree string // the tree the log was written in
}

// packageTest is RunPackageTests in the tree build makes at dir, unless a run with the same inputs (the cache key
// of the checkout, the spliced files, the package, the compiler and the tools) already passed, in this gate run or
// in an earlier one, or ran in this gate run. The tree is made only when the test runs.
func (g *Gate) packageTest(dir string, spliced map[string]string, pkg, compiler string, build func(string)) (bool, string) {
	key := ""
	if g.Results != nil {
		if k, err := g.Results.TestKey(g.Repo.Root, g.trackedFiles(), spliced, pkg, compiler, CompilerEnv()); err == nil {
			key = k
		}
	}
	if key == "" {
		build(dir)
		return RunPackageTests(dir, pkg, compiler)
	}
	g.testMemoMu.Lock()
	if g.testMemo == nil {
		g.testMemo = map[string]*testMemo{}
	}
	m := g.testMemo[key]
	if m == nil {
		m = &testMemo{}
		g.testMemo[key] = m
	}
	g.testMemoMu.Unlock()
	m.once.Do(func() {
		rel := newRelocator(dir)
		if s, ok := g.Results.load("tests", key); ok && s.Code == 0 {
			g.Results.TestHits.Add(1)
			m.ok, m.log, m.tree = true, rel.in(string(s.Stdout)), dir
			return
		}
		g.Results.TestRuns.Add(1)
		build(dir)
		m.ok, m.log = runPackageTestsRaw(dir, pkg, compiler)
		m.tree = dir
		if relocated := rel.out(m.log); m.ok && (g.Results.Volatile == "" || !strings.Contains(relocated, g.Results.Volatile)) {
			g.Results.store("tests", key, &storedRun{Code: 0, Stdout: []byte(relocated)})
		}
	})
	log := m.log
	if m.tree != dir {
		log = strings.ReplaceAll(log, m.tree, dir)
	}
	return m.ok, py.Tail(py.Universal(log), 1500)
}

// RunTests is porter_gate.run_tests: each owning package's unit tests against the spliced tree, on both compilers;
// a failure counts only when the unspliced tree passes. Every (package, compiler) runs in its own hard-linked tree,
// concurrently. A package whose unspliced tree fails on the first compiler is blocked there and not judged on the
// others (Python breaks out of the compiler loop), so their unspliced runs wait for that verdict and are made only
// when it is read; a package the baseline lists as blocked runs the other compilers only after the first one's
// verdict too. Blocked packages are recorded in g.Blocked.
func (g *Gate) RunTests(files []SplicedFile, results *Results, scratch string) {
	defer g.timed("package tests in "+filepath.Base(filepath.Dir(scratch)), time.Now())
	packages := map[string][]string{}
	var order []string
	texts := map[string]string{}
	for _, f := range files {
		pkg := g.Repo.PackageOf(f.Path)
		if _, ok := packages[pkg]; !ok {
			order = append(order, pkg)
		}
		packages[pkg] = append(packages[pkg], f.Keys...)
		texts[f.Path] = f.Text
	}
	sort.Strings(order)
	type job struct{ pkg, compiler string }
	var jobs []job
	var pkgs []string
	for _, pkg := range order {
		if pkg == "" {
			for _, k := range packages[pkg] {
				results.Diverge(k, "tests", "no dub sub-package owns the hand module")
			}
			continue
		}
		pkgs = append(pkgs, pkg)
		for _, c := range Compilers {
			jobs = append(jobs, job{pkg, c})
		}
	}
	build := func(spliced bool) func(string) {
		return func(dir string) {
			g.HardlinkTree(dir)
			if !spliced {
				return
			}
			for path, text := range texts {
				rel, err := filepath.Rel(g.Repo.Root, path)
				if err != nil {
					panic(err)
				}
				target := filepath.Join(dir, rel)
				temporary := target + ".porter-tmp"
				if err := os.WriteFile(temporary, []byte(text), 0o644); err != nil {
					panic(err)
				}
				if err := os.Rename(temporary, target); err != nil {
					panic(err)
				}
			}
		}
	}
	slots := g.TestJobs
	if slots < 1 {
		slots = 1
	}
	sem := make(chan struct{}, slots)
	var mu sync.Mutex
	spliced := map[job]*testRun{}
	pristine := map[job]*testRun{}
	run := func(j job, isSpliced bool) *testRun {
		sem <- struct{}{}
		defer func() { <-sem }()
		name, files := "pristine", map[string]string(nil)
		if isSpliced {
			name, files = "spliced", texts
		}
		dir := filepath.Join(scratch, fmt.Sprintf("%s-%s-%s", name, j.pkg, j.compiler))
		ok, log := g.packageTest(dir, files, j.pkg, j.compiler, build(isSpliced))
		r := &testRun{j.pkg, j.compiler, ok, log}
		mu.Lock()
		if isSpliced {
			spliced[j] = r
		} else {
			pristine[j] = r
		}
		mu.Unlock()
		return r
	}
	blockedOnFirst := func(pkg string) bool {
		mu.Lock()
		defer mu.Unlock()
		b := pristine[job{pkg, Compilers[0]}]
		return b != nil && !b.ok
	}
	listed := g.listedBlocked()
	g.limited(len(pkgs), len(pkgs), func(i int) {
		pkg := pkgs[i]
		firstDone := make(chan struct{})
		g.limited(len(Compilers), len(Compilers), func(ci int) {
			c := Compilers[ci]
			if ci == 0 {
				defer close(firstDone)
			} else if listed[":"+pkg+"/"+Compilers[0]] {
				// Listed as blocked on the first compiler: wait for its verdict before running the others.
				if <-firstDone; blockedOnFirst(pkg) {
					return
				}
			}
			if r := run(job{pkg, c}, true); !r.ok {
				if ci > 0 {
					if <-firstDone; blockedOnFirst(pkg) {
						return // blocked on the first compiler: this one is not judged
					}
				}
				run(job{pkg, c}, false) // the unspliced tree, only where a spliced run failed
			}
		})
	})
	for _, j := range jobs {
		r := spliced[j]
		if r == nil || r.ok {
			continue
		}
		// A package blocked on DMD is not judged on LDC (Python breaks out of the compiler loop).
		if j.compiler != Compilers[0] {
			if b := pristine[job{j.pkg, Compilers[0]}]; b != nil && !b.ok {
				continue
			}
		}
		b := pristine[j]
		if !b.ok {
			why := ""
			if lines := py.SplitLines(py.Strip(b.log), false); len(lines) > 0 {
				why = py.Tail(lines[len(lines)-1], 200)
			}
			for _, k := range packages[j.pkg] {
				if cur := results.Get(k); cur != nil {
					results.mu.Lock()
					cur.Blocked = fmt.Sprintf(":%s unit tests fail on %s without any splice", j.pkg, j.compiler)
					results.mu.Unlock()
				}
			}
			g.blockedMu.Lock()
			g.Blocked[":"+j.pkg+"/"+j.compiler] = fmt.Sprintf("%d spliced type(s) uncertified: %s", len(packages[j.pkg]), why)
			g.blockedMu.Unlock()
			continue
		}
		for _, k := range packages[j.pkg] {
			results.Diverge(k, "tests", fmt.Sprintf(":%s unit tests fail on %s: %s", j.pkg, j.compiler, py.Tail(r.log, 300)))
		}
	}
}

// listedBlocked are api/porter-baseline.json's "blocked" keys (":<package>/<compiler>"). They only order the
// test runs: a package listed as blocked on the first compiler runs the other compilers after it.
func (g *Gate) listedBlocked() map[string]bool {
	out := map[string]bool{}
	if b, err := LoadOrdered(filepath.Join(g.Repo.Root, "api", "porter-baseline.json")); err == nil {
		if known := dictOf(b, "blocked"); known != nil {
			for _, k := range known.Keys() {
				out[k] = true
			}
		}
	}
	return out
}

// testParallel runs package tests at most TestJobs at a time.
func (g *Gate) testParallel(n int, f func(int)) { g.limited(g.TestJobs, n, f) }
