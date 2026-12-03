// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/body"
)

// Translation validation (ADR-037, compiler-ir.md 5.1; Phase B slice B9). The same batch is built twice: base, with
// the lowering only (--opt=none), and opt, with an optimizer pass list. Each tree runs its bodies' `port:oracle`
// replays (D against Temurin's goldens) and their `port:record` records (what D observed per case, record mode) on
// DMD and LDC. A body passes when its replays pass in both trees on both compilers and its records are equal
// between the trees. On a mismatch, the opt tree is rebuilt with growing prefixes of the pass list, by bisection, and
// the first pass after which the body breaks is named: at most ⌈log₂ passes⌉ rebuilds.
//
// A tree is the D text of the batch's modules, by path relative to the tree's root (an import directory that comes
// before the checkout's). The trees are built by a TVBuilder: from a FIR corpus through the optimizer passes and the
// printer (tvfir.go), or from the existing emitter's output (tvcorpus.go), which has no FIR to optimize yet and so
// builds only --opt=none.

// TVTree is one build of a batch: module text by path relative to the tree's root.
type TVTree map[string]string

// TVBuilder builds the batch with a pass list (nil: --opt=none).
type TVBuilder func(passes []string) (TVTree, error)

// TVBody is one body translation validation checks.
type TVBody struct {
	Element string
	Module  string // the D module holding its replay and record
	Replay  bool   // it has a port:oracle replay
	Record  bool   // it has a port:record record
}

// TVOutcome is one tree's run on one compiler.
type TVOutcome struct {
	Replays map[string]string            // element -> "" (passed) or the failure
	Records map[string]map[string]string // element -> case -> observed
	Failed  map[string]string            // module -> why its runner didn't build or run
}

// TVRun is one tree's outcomes by compiler.
type TVRun map[string]*TVOutcome

// TVMismatch is one body translation validation rejects.
type TVMismatch struct {
	Element, Compiler, Why string
}

// TVOptions are a translation validation run's settings.
type TVOptions struct {
	Passes      []string // the opt tree's pass list; nil is --opt=none against itself
	Compilers   []string // default: Compilers
	Scratch     string
	ImportPaths []string // searched after the tree (the checkout's packages)
	Log         func(string)
}

// TVReport is a translation validation run's result.
type TVReport struct {
	Passes     []string
	Bodies     int
	Replays    int // replays run per tree and compiler
	Records    int // recorded cases per tree and compiler
	Mismatches []TVMismatch
	// FirstBad names, for each mismatched body, the first pass after which it breaks ("" when the base tree itself
	// fails it, which no pass can be blamed for).
	FirstBad map[string]string
	Rebuilds int // opt trees built by the bisection
}

// Green reports whether every body passed.
func (r *TVReport) Green() bool { return len(r.Mismatches) == 0 }

// RunTV validates bodies between the base tree and the opt tree of build.
func RunTV(bodies []TVBody, build TVBuilder, opts TVOptions) (*TVReport, error) {
	if len(opts.Compilers) == 0 {
		opts.Compilers = Compilers
	}
	if opts.Log == nil {
		opts.Log = func(string) {}
	}
	report := &TVReport{Passes: opts.Passes, Bodies: len(bodies), FirstBad: map[string]string{}}
	modules := tvModules(bodies)
	run := func(name string, passes []string) (TVRun, error) {
		tree, err := build(passes)
		if err != nil {
			return nil, err
		}
		return runTree(filepath.Join(opts.Scratch, name), tree, modules, opts)
	}
	base, err := run("base", nil)
	if err != nil {
		return nil, fmt.Errorf("base tree: %w", err)
	}
	opt, err := run("opt", opts.Passes)
	if err != nil {
		return nil, fmt.Errorf("opt tree: %w", err)
	}
	for _, o := range base {
		for _, b := range bodies {
			if b.Replay {
				report.Replays++
			}
			report.Records += len(o.Records[b.Element])
		}
		break
	}
	report.Mismatches = compareTV(bodies, base, opt, opts.Compilers)
	if report.Green() {
		return report, nil
	}
	broken := map[string]bool{}
	for _, m := range report.Mismatches {
		broken[m.Element] = true
	}
	var candidates []string
	for el := range broken {
		if baseFails(el, bodies, base, opts.Compilers) {
			report.FirstBad[el] = ""
			continue
		}
		candidates = append(candidates, el)
	}
	sort.Strings(candidates)
	if len(candidates) == 0 || len(opts.Passes) == 0 {
		return report, nil
	}
	// Bisection: prefix 0 is the base tree (good for every candidate) and prefix n the opt tree (bad); each probe
	// builds a prefix once, shared by every candidate that needs it.
	probes := map[int]TVRun{0: base, len(opts.Passes): opt}
	probe := func(k int) (TVRun, error) {
		if r, ok := probes[k]; ok {
			return r, nil
		}
		r, err := run(fmt.Sprintf("opt-%02d", k), opts.Passes[:k])
		if err != nil {
			return nil, err
		}
		report.Rebuilds++
		opts.Log(fmt.Sprintf("tv: bisect: built the first %d of %d passes (through %s)", k, len(opts.Passes),
			opts.Passes[k-1]))
		probes[k] = r
		return r, nil
	}
	for _, el := range candidates {
		lo, hi := 0, len(opts.Passes)
		for hi-lo > 1 {
			mid := (lo + hi) / 2
			r, err := probe(mid)
			if err != nil {
				return nil, fmt.Errorf("bisect: %w", err)
			}
			if len(compareTV(only(bodies, el), base, r, opts.Compilers)) > 0 {
				hi = mid
			} else {
				lo = mid
			}
		}
		report.FirstBad[el] = opts.Passes[hi-1]
	}
	return report, nil
}

func only(bodies []TVBody, el string) []TVBody {
	for _, b := range bodies {
		if b.Element == el {
			return []TVBody{b}
		}
	}
	return nil
}

func tvModules(bodies []TVBody) []string {
	seen := map[string]bool{}
	var out []string
	for _, b := range bodies {
		if !seen[b.Module] {
			seen[b.Module] = true
			out = append(out, b.Module)
		}
	}
	sort.Strings(out)
	return out
}

// baseFails reports whether the base tree already fails a body: its replay fails, or a record is missing.
func baseFails(el string, bodies []TVBody, base TVRun, compilers []string) bool {
	b := only(bodies, el)
	if len(b) == 0 {
		return true
	}
	for _, c := range compilers {
		o := base[c]
		if o == nil || o.Failed[b[0].Module] != "" {
			return true
		}
		if v, ok := o.Replays[el]; b[0].Replay && (!ok || v != "") {
			return true
		}
		if b[0].Record && len(o.Records[el]) == 0 {
			return true
		}
	}
	return false
}

// compareTV is every body's failures: a replay that fails in either tree, a module whose runner failed, a record
// missing from either tree, and a case whose records differ.
func compareTV(bodies []TVBody, base, opt TVRun, compilers []string) []TVMismatch {
	var out []TVMismatch
	for _, b := range bodies {
		for _, c := range compilers {
			add := func(format string, args ...any) {
				out = append(out, TVMismatch{b.Element, c, fmt.Sprintf(format, args...)})
			}
			for _, side := range []struct {
				name string
				run  TVRun
			}{{"base", base}, {"opt", opt}} {
				o := side.run[c]
				switch {
				case o == nil:
					add("%s: no run", side.name)
				case o.Failed[b.Module] != "":
					add("%s: %s", side.name, o.Failed[b.Module])
				case b.Replay && o.Replays[b.Element] != "":
					add("%s: replay fails: %s", side.name, o.Replays[b.Element])
				case b.Replay:
					if _, ok := o.Replays[b.Element]; !ok {
						add("%s: replay did not run", side.name)
					}
				}
			}
			if !b.Record || base[c] == nil || opt[c] == nil {
				continue
			}
			want, got := base[c].Records[b.Element], opt[c].Records[b.Element]
			if len(want) == 0 {
				add("base: no record")
				continue
			}
			var cases []string
			for k := range want {
				cases = append(cases, k)
			}
			for k := range got {
				if _, ok := want[k]; !ok {
					cases = append(cases, k)
				}
			}
			sort.Strings(cases)
			for _, k := range cases {
				w, okw := want[k]
				g, okg := got[k]
				if !okw || !okg || w != g {
					add("record of case %s: base %s, opt %s", k, recordText(w, okw), recordText(g, okg))
					break
				}
			}
		}
	}
	return out
}

func recordText(v string, ok bool) string {
	if !ok {
		return "(none)"
	}
	return head(v, 120)
}

// runTree writes a tree under dir and runs its modules' replays and records on each compiler: one runner over every
// module, and when that one does not build, one runner per module, so a module that doesn't compile fails only its
// own bodies.
func runTree(dir string, tree TVTree, modules []string, opts TVOptions) (TVRun, error) {
	if err := os.RemoveAll(dir); err != nil {
		return nil, err
	}
	src := filepath.Join(dir, "src")
	for rel, text := range tree {
		path := filepath.Join(src, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			return nil, err
		}
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			return nil, err
		}
	}
	if err := os.WriteFile(filepath.Join(src, body.RecordModule+".d"), []byte(body.RecordModuleText), 0o644); err != nil {
		return nil, err
	}
	out := TVRun{}
	var mu sync.Mutex
	parallel(len(opts.Compilers), func(i int) {
		c := opts.Compilers[i]
		o := &TVOutcome{Replays: map[string]string{}, Records: map[string]map[string]string{},
			Failed: map[string]string{}}
		stdout, why := runTVRunner(filepath.Join(dir, c+"-all"), src, c, modules, opts.ImportPaths)
		if why != "" && len(modules) > 1 {
			opts.Log(fmt.Sprintf("tv: %s: the runner over %d modules failed (%s); one runner per module",
				c, len(modules), head(why, 200)))
			stdouts, whys := make([]string, len(modules)), make([]string, len(modules))
			parallel(len(modules), func(j int) {
				stdouts[j], whys[j] = runTVRunner(filepath.Join(dir, fmt.Sprintf("%s-%03d", c, j)), src, c,
					[]string{modules[j]}, opts.ImportPaths)
			})
			stdout, why = strings.Join(stdouts, "\n"), ""
			for j, w := range whys {
				if w != "" {
					o.Failed[modules[j]] = w
				}
			}
		} else if why != "" {
			o.Failed[modules[0]] = why
		}
		parseTVOutput(stdout, o)
		mu.Lock()
		out[c] = o
		mu.Unlock()
	})
	return out, nil
}

// parseTVOutput reads a runner's PASS, FAIL and RECORD lines.
func parseTVOutput(stdout string, o *TVOutcome) {
	for _, line := range strings.Split(stdout, "\n") {
		parts := strings.SplitN(line, "\t", 3)
		switch {
		case len(parts) >= 2 && parts[0] == "PASS":
			if el, ok := strings.CutPrefix(parts[1], "oracle "); ok {
				o.Replays[el] = ""
			}
		case len(parts) == 3 && parts[0] == "FAIL":
			if el, ok := strings.CutPrefix(parts[1], "oracle "); ok {
				o.Replays[el] = parts[2]
			}
		}
	}
	for el, cases := range body.ParseRecords(stdout) {
		o.Records[el] = cases
	}
}

// tvRunner is the runner's source: every `port:oracle` and `port:record` unittest of the given modules, and no
// other test.
func tvRunner(modules []string) string {
	var b strings.Builder
	b.WriteString("module flint_port_tv_runner;\n\nimport core.runtime : Runtime, UnitTestResult;\n")
	for i, m := range modules {
		fmt.Fprintf(&b, "static import target%d = %s;\n", i, m)
	}
	b.WriteString(`
shared static this()
{
    Runtime.extendedModuleUnitTester = () => UnitTestResult(0, 0, true, false);
}

void run(alias target)() @system
{
    import core.stdc.stdio : printf;

    static foreach (test; __traits(getUnitTests, target))
    {{
        static foreach (uda; __traits(getAttributes, test))
        {
            static if (is(typeof(uda) == string) && uda.length > 12 && (uda[0 .. 12] == "port:oracle " ||
                uda[0 .. 12] == "port:record "))
            {
                try
                {
                    test();
                    printf("PASS\t%.*s\n", cast(int) uda.length - 5, uda.ptr + 5);
                }
                catch (Throwable e)
                {
                    printf("FAIL\t%.*s\t%.*s(%d): %.*s\n", cast(int) uda.length - 5, uda.ptr + 5,
                        cast(int) e.file.length, e.file.ptr, cast(int) e.line, cast(int) e.msg.length, e.msg.ptr);
                }
            }
        }
    }}
}

void main() @system
{
`)
	for i := range modules {
		fmt.Fprintf(&b, "    run!target%d();\n", i)
	}
	b.WriteString("}\n")
	return b.String()
}

// runTVRunner builds and runs one runner; it returns the runner's stdout, or why it didn't build or run.
func runTVRunner(dir, src, compiler string, modules, importPaths []string) (string, string) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err.Error()
	}
	source := filepath.Join(dir, "runner.d")
	if err := os.WriteFile(source, []byte(tvRunner(modules)), 0o644); err != nil {
		return "", err.Error()
	}
	// As Porter.runReplays: natives the import closure declares but the replays never call are left unresolved.
	args := []string{"-unittest", "-i", "-preview=dip1000", "-L--unresolved-symbols=ignore-all", "-I" + src}
	for _, p := range importPaths {
		args = append(args, "-I"+p)
	}
	args = append(args, "-of="+filepath.Join(dir, "runner"), source)
	cmd := exec.Command(compiler, args...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return "", "the runner does not build: " + FirstError(stderr.String())
	}
	// The runner runs in its own directory, as Porter.runReplays' does; the oracle's sandbox (compiler Phase A
	// round 2) moves a file-creating body into a private directory from there.
	run := exec.Command(filepath.Join(dir, "runner"))
	run.Dir = dir
	var stdout bytes.Buffer
	stderr.Reset()
	run.Stdout, run.Stderr = &stdout, &stderr
	if err := run.Run(); err != nil {
		return stdout.String(), "the runner failed: " + tail(stderr.String(), 300)
	}
	return stdout.String(), ""
}

// ParseOpt reads --opt: "none" (or empty) is no pass, "all" is every registered optimizer pass in order, else a
// comma-separated list of known passes.
func ParseOpt(value string, registered []string) ([]string, error) {
	switch value {
	case "", "none":
		return nil, nil
	case "all":
		return append([]string(nil), registered...), nil
	}
	known := map[string]bool{}
	for _, p := range registered {
		known[p] = true
	}
	var out []string
	for _, p := range strings.Split(value, ",") {
		if !known[p] {
			return nil, fmt.Errorf("--opt: unknown optimizer pass %q (registered: %s)", p,
				strings.Join(registered, ", "))
		}
		out = append(out, p)
	}
	return out, nil
}

// String is the report's text summary.
func (r *TVReport) String() string {
	var b strings.Builder
	opt := "none"
	if len(r.Passes) > 0 {
		opt = strings.Join(r.Passes, ",")
	}
	fmt.Fprintf(&b, "tv --opt=%s: %d bodies, %d replays and %d recorded cases per tree and compiler", opt, r.Bodies,
		r.Replays, r.Records)
	if r.Green() {
		b.WriteString(": green\n")
		return b.String()
	}
	fmt.Fprintf(&b, ": %d mismatches, %d bisection rebuilds\n", len(r.Mismatches), r.Rebuilds)
	for _, m := range r.Mismatches {
		fmt.Fprintf(&b, "  %s (%s): %s\n", m.Element, m.Compiler, m.Why)
	}
	var els []string
	for el := range r.FirstBad {
		els = append(els, el)
	}
	sort.Strings(els)
	for _, el := range els {
		if r.FirstBad[el] == "" {
			fmt.Fprintf(&b, "  %s: fails in the base tree\n", el)
		} else {
			fmt.Fprintf(&b, "  %s: first broken by pass %s\n", el, r.FirstBad[el])
		}
	}
	return b.String()
}
