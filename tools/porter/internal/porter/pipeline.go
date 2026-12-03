// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

// --pipeline: port and check JDK packages with one command (docs/spring/phase2/porter-plan.md; coordination's
// jdk-porter-program.md, W2). For the Java packages it is given:
//  1. emit their deferred types in place (--strip-pending: only finished members land);
//  2. write a closure probe for every generated leaf (--probes);
//  3. per touched DUB package, in parallel: audit the link closure, add each porter probe's undeclared leaves and
//     write a new leaf's budget under new-module-rule (ceil(measured x 1.10), bytes and templates), until the audit
//     report stops changing them;
//  4. regenerate the API pages, then, with --commit, commit and run each touched package's definition of done and
//     the structural and api gates, in parallel.
// Run it under the measurement hold. Nothing is pushed.

// PipelineOptions are --pipeline's settings.
type PipelineOptions struct {
	Selectors []string
	Packages  []string // DUB packages to probe, settle and check as well (alone: no emit)
	Jobs      int
	Commit    string // a commit message: commit the result and run the checks; "" stops after the audits
	// Oracle records and replays the Temurin oracle for every translated and hand-written body (--oracle).
	Oracle bool
	// TV runs translation validation after the oracle (--tv).
	TV bool
}

// PackageReport is one DUB package's outcome.
type PackageReport struct {
	Package     string   `json:"package"`
	Probes      int      `json:"probes"`
	AuditRounds int      `json:"auditRounds"`
	Records     []string `json:"moduleRecords,omitempty"`
	Problems    []string `json:"problems,omitempty"`
	Checks      string   `json:"checks,omitempty"`
	Failed      []string `json:"failedSteps,omitempty"`
}

type auditReport struct {
	Probes  map[string]map[string]map[string]json.RawMessage `json:"probes"`
	Budgets map[string]map[string]struct {
		TemplateInstances int `json:"template_instances"`
		Profiles          map[string]struct {
			IncrementalLinkedBytes int `json:"incremental_linked_bytes"`
		} `json:"profiles"`
	} `json:"budgets"`
	Problems       []string `json:"problems"`
	BudgetProblems []string `json:"budget_problems"`
}

type probeProfile struct {
	SignedDeltaBytes int               `json:"signed_delta_bytes"`
	Violations       map[string]string `json:"violations"`
}

var pipelineFileRe = regexp.MustCompile(`^(framework/[^/]+)/`)

// changedPaths is the repository's changed and untracked paths (git status --porcelain).
func changedPaths(root string) (map[string]bool, error) {
	out, err := exec.Command("git", "-C", root, "status", "--porcelain", "--untracked-files=all").Output()
	if err != nil {
		return nil, err
	}
	paths := map[string]bool{}
	for _, line := range strings.Split(string(out), "\n") {
		if len(line) > 3 {
			paths[strings.TrimSpace(line[3:])] = true
		}
	}
	return paths, nil
}

func runLogged(root, log string, name string, args ...string) error {
	cmd := exec.Command(name, args...)
	cmd.Dir = root
	file, err := os.Create(log)
	if err != nil {
		return err
	}
	defer file.Close()
	cmd.Stdout, cmd.Stderr = file, file
	return cmd.Run()
}

// readAudit parses jdk_link_closure.py's report, which ends its output with one JSON object.
func readAudit(path string) (*auditReport, error) {
	text, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	start, end := bytes.IndexByte(text, '{'), bytes.LastIndexByte(text, '}')
	if start < 0 || end < start {
		return nil, fmt.Errorf("%s: no report (%s)", path, strings.TrimSpace(string(text[max(0, len(text)-300):])))
	}
	var report auditReport
	if err := json.Unmarshal(text[start:end+1], &report); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return &report, nil
}

// leafBudgets is a package's leaf-budgets.json as text plus its rows, so new rows are appended without rewriting
// the rows lanes wrote.
type leafBudgets struct {
	path string
	text string
	rows map[string]map[string]int
}

func loadBudgets(dir string) (*leafBudgets, error) {
	b := &leafBudgets{path: filepath.Join(dir, "leaf-budgets.json"), rows: map[string]map[string]int{}}
	text, err := os.ReadFile(b.path)
	if os.IsNotExist(err) {
		b.text = "{\n}\n"
		return b, nil
	}
	if err != nil {
		return nil, err
	}
	b.text = string(text)
	var rows map[string]json.RawMessage
	if err := json.Unmarshal(text, &rows); err != nil {
		return nil, fmt.Errorf("%s: %w", b.path, err)
	}
	for leaf, raw := range rows {
		var row map[string]any
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, err
		}
		b.rows[leaf] = map[string]int{}
		for k, v := range row {
			if f, ok := v.(float64); ok {
				b.rows[leaf][k] = int(f)
			}
		}
	}
	return b, nil
}

func budgetRowText(leaf string, bytes, templates int, control string) string {
	extra := ""
	if control != "" {
		extra = fmt.Sprintf("    \"control\": %q,\n", control)
	}
	return fmt.Sprintf("  %q: {\n%s    \"incremental_linked_bytes\": %d,\n    \"template_instances\": %d\n  }",
		leaf, extra, bytes, templates)
}

// set writes a row the pipeline owns: appended when new, replaced in place when this run created it.
func (b *leafBudgets) set(leaf string, bytes, templates int, owned bool, control string) {
	row := budgetRowText(leaf, bytes, templates, control)
	if _, ok := b.rows[leaf]; ok && owned {
		re := regexp.MustCompile(`(?s)  ` + regexp.QuoteMeta(fmt.Sprintf("%q", leaf)) + `: \{\n.*?\n  \}`)
		b.text = re.ReplaceAllLiteralString(b.text, row)
	} else if !ok {
		body := strings.TrimRight(strings.TrimSuffix(strings.TrimRight(b.text, " \t\n"), "}"), " \t\n")
		sep := ",\n"
		if strings.TrimSpace(body) == "{" {
			sep = "\n"
		}
		b.text = body + sep + row + "\n}\n"
	}
	b.rows[leaf] = map[string]int{"incremental_linked_bytes": bytes, "template_instances": templates}
}

func newModuleRule(measured int) int {
	if measured <= 0 {
		return 0
	}
	return int(math.Ceil(float64(measured) * 1.10))
}

// settleFromAudit applies one audit report to a package's porter probes and new budgets. `owned` holds the leaves
// whose budget rows this run created. It returns whether anything changed and the module-record rows still listed.
func (r *Repo) settleFromAudit(pkg, dir string, report *auditReport, owned map[string]bool,
	porterLeaf func(string) bool) (bool, []string, error) {
	budgets, err := loadBudgets(dir)
	if err != nil {
		return false, nil, err
	}
	changed := false
	var records []string
	leaves := make([]string, 0, len(report.Probes))
	for leaf := range report.Probes {
		leaves = append(leaves, leaf)
	}
	sort.Strings(leaves)
	for _, leaf := range leaves {
		// a lane's probes (any other name, or a "type" probe the lane wrote) only gain the porter-written leaves
		// they now link; their budget rows are the lane's, except a porter-written leaf's missing row
		names := make([]string, 0, len(report.Probes[leaf]))
		for name := range report.Probes[leaf] {
			names = append(names, name)
		}
		sort.Strings(names)
		for _, name := range names {
			path := filepath.Join(dir, probeDirectory, leaf, name+".json")
			if !isFile(path) || (name == probeName && generatedProbe(path)) {
				continue
			}
			var undeclared []string
			for _, profile := range []string{"O3", "Oz"} {
				var p probeProfile
				if raw, ok := report.Probes[leaf][name][profile]; ok && json.Unmarshal(raw, &p) == nil {
					for violation := range p.Violations {
						if l, ok := strings.CutPrefix(violation, "undeclared leaf "); ok {
							undeclared = append(undeclared, l)
						}
					}
				}
			}
			sort.Strings(undeclared)
			grew, err := settleHandProbe(path, undeclared, porterLeaf)
			if err != nil {
				return false, nil, err
			}
			changed = changed || grew
			if _, exists := budgets.rows[leaf]; !exists && porterLeaf(leaf) {
				if measured, ok := report.Budgets[leaf][name]; ok && len(measured.Profiles) > 0 {
					delta := 0
					for _, profile := range measured.Profiles {
						delta = max(delta, profile.IncrementalLinkedBytes)
					}
					owned[leaf] = true
					budgets.set(leaf, newModuleRule(delta), newModuleRule(measured.TemplateInstances), true, "")
					changed = true
				}
			}
		}
		probe, ok := report.Probes[leaf][probeName]
		path := filepath.Join(dir, probeDirectory, leaf, probeName+".json")
		if !ok || !isFile(path) {
			continue
		}
		var record ProbeRecord
		text, err := os.ReadFile(path)
		if err != nil {
			return false, nil, err
		}
		if err := json.Unmarshal(text, &record); err != nil {
			return false, nil, fmt.Errorf("%s: %w", path, err)
		}
		if !strings.HasPrefix(record.Source, probeSourceDir+"/") {
			continue // a lane's probe
		}
		have := map[string]bool{leaf: true}
		for _, l := range record.Leaves {
			have[l] = true
		}
		grew, delta := false, 0
		for _, profile := range []string{"O3", "Oz"} {
			var p probeProfile
			if raw, ok := probe[profile]; ok && json.Unmarshal(raw, &p) == nil {
				delta = max(delta, p.SignedDeltaBytes)
				for violation := range p.Violations {
					kind, module, _ := strings.Cut(violation, " ")
					switch {
					case kind == "undeclared" && strings.HasPrefix(module, "leaf "):
						if l := strings.TrimPrefix(module, "leaf "); !have[l] {
							record.Leaves, have[l], grew = append(record.Leaves, l), true, true
						}
					case strings.HasPrefix(violation, "undeclared module records "):
						if !have["flint.java.lang"] {
							record.Leaves, have["flint.java.lang"], grew = append(record.Leaves, "flint.java.lang"), true, true
						}
						records = append(records, fmt.Sprintf("link|%s|%s|%s|%s|%s", pkg, leaf, probeName, profile, violation))
					}
				}
			}
		}
		if grew {
			changed = true
			if err := writeRecord(path, record); err != nil {
				return false, nil, err
			}
		}
		templates := 0
		if measured, ok := report.Budgets[leaf][probeName]; ok {
			templates = newModuleRule(measured.TemplateInstances)
			if len(measured.Profiles) > 0 { // measured against the row's control: what the leaf itself adds
				delta = 0
				for _, profile := range measured.Profiles {
					delta = max(delta, profile.IncrementalLinkedBytes)
				}
			}
		}
		want := newModuleRule(delta)
		control := ""
		if isFile(filepath.Join(dir, controlDir, leaf+".d")) {
			rel, _ := filepath.Rel(r.Root, filepath.Join(dir, controlDir, leaf+".d"))
			control = rel
		}
		if _, exists := budgets.rows[leaf]; !exists {
			owned[leaf] = true
			budgets.set(leaf, want, templates, true, control)
			changed = true
		} else if owned[leaf] && (budgets.rows[leaf]["incremental_linked_bytes"] != want ||
			budgets.rows[leaf]["template_instances"] != templates) {
			budgets.set(leaf, want, templates, true, control)
			changed = true
		}
	}
	if changed {
		if err := os.WriteFile(budgets.path, []byte(budgets.text), 0o644); err != nil {
			return false, nil, err
		}
	}
	sort.Strings(records)
	return changed, uniqueStrings(records), nil
}

func uniqueStrings(sorted []string) []string {
	var out []string
	for i, s := range sorted {
		if i == 0 || s != sorted[i-1] {
			out = append(out, s)
		}
	}
	return out
}

// Pipeline runs --pipeline and prints a JSON report; it exits 1 when a touched package fails a check.
func (p *Porter) Pipeline(opts PipelineOptions, stdout, stderr io.Writer) int {
	root := p.Repo.Root
	scratch, err := os.MkdirTemp("", "flint-porter-pipeline-")
	if err != nil {
		panic(err)
	}
	before, err := changedPaths(root)
	if err != nil {
		panic(err)
	}
	started := time.Now()
	if len(opts.Selectors) > 0 {
		if status := p.EmitMain(EmitOptions{Selectors: opts.Selectors, InPlace: true, StripPending: true,
			Oracle: opts.Oracle, TV: opts.TV},
			io.Discard, stderr); status != 0 {
			return status
		}
	}
	emitted := time.Since(started)
	after, err := changedPaths(root)
	if err != nil {
		panic(err)
	}
	touched := map[string]string{}
	for path := range after {
		if before[path] {
			continue
		}
		if m := pipelineFileRe.FindStringSubmatch(path); m != nil {
			dir := filepath.Join(root, m[1])
			if name := p.Repo.PackageOf(filepath.Join(dir, "dub.sdl")); name != "" {
				touched[name] = dir
			}
		}
	}
	for _, name := range opts.Packages {
		dir, err := p.Repo.packageDir(name)
		if err != nil {
			fmt.Fprintf(stderr, "error: %v\n", err)
			return 1
		}
		touched[name] = dir
	}
	names := make([]string, 0, len(touched))
	for name := range touched {
		names = append(names, name)
	}
	sort.Strings(names)
	if _, err := p.Repo.WriteProbes(names, stderr); err != nil {
		fmt.Fprintf(stderr, "error: %v\n", err)
		return 1
	}
	jobs := opts.Jobs
	if jobs <= 0 {
		jobs = 4
	}
	porterLeaf := p.Repo.porterLeaves()
	reports := make([]*PackageReport, len(names))
	var wait sync.WaitGroup
	gate := make(chan struct{}, jobs)
	for i, name := range names {
		wait.Add(1)
		go func(i int, name string) {
			defer wait.Done()
			gate <- struct{}{}
			defer func() { <-gate }()
			rep := &PackageReport{Package: name}
			reports[i] = rep
			dir := touched[name]
			entries, _ := filepath.Glob(filepath.Join(dir, probeDirectory, "*", probeName+".json"))
			rep.Probes = len(entries)
			owned := map[string]bool{}
			for round := 1; round <= 5; round++ {
				rep.AuditRounds = round
				log := filepath.Join(scratch, fmt.Sprintf("audit-%s-%d.out", name, round))
				_ = runLogged(root, log, "python3", "tools/jdk_link_closure.py", "--package", name)
				report, err := readAudit(log)
				if err != nil {
					rep.Problems = append(rep.Problems, err.Error())
					return
				}
				changed, records, err := p.Repo.settleFromAudit(name, dir, report, owned, porterLeaf)
				if err != nil {
					rep.Problems = append(rep.Problems, err.Error())
					return
				}
				rep.Records = records
				if !changed {
					for _, problem := range report.Problems {
						if !strings.Contains(problem, "undeclared module records") {
							rep.Problems = append(rep.Problems, problem)
						}
					}
					rep.Problems = append(rep.Problems, report.BudgetProblems...)
					return
				}
			}
			rep.Problems = append(rep.Problems, "the probes did not settle in 5 audits")
		}(i, name)
	}
	wait.Wait()
	for _, tool := range [][]string{{"tools/api_differences.py", "--write"}, {"tools/jdk_coverage.py", "--table"}} {
		_ = runLogged(root, filepath.Join(scratch, filepath.Base(tool[0])+".log"), "python3", tool...)
	}
	failed := false
	if opts.Commit != "" {
		add := exec.Command("git", "-C", root, "add", "-A", "--", "framework", "api", "docs/spring")
		if out, err := add.CombinedOutput(); err != nil {
			fmt.Fprintf(stderr, "git add: %v %s\n", err, out)
			return 1
		}
		commit := exec.Command("git", "-C", root, "commit", "-q", "-m", opts.Commit, "-m",
			"Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>")
		if out, err := commit.CombinedOutput(); err != nil {
			fmt.Fprintf(stderr, "git commit: %v %s\n", err, out)
			return 1
		}
		for i, name := range names {
			wait.Add(1)
			go func(rep *PackageReport, name string) {
				defer wait.Done()
				gate <- struct{}{}
				defer func() { <-gate }()
				log := filepath.Join(scratch, "dod-"+name+".json")
				rel, _ := filepath.Rel(root, touched[name])
				err := runLogged(root, log, "python3", "tools/gates.py", "--module", rel, "--definition-of-done",
					"--no-apps", "--json")
				rep.Checks = "pass"
				if err != nil {
					rep.Checks = "fail"
					rep.Failed = failedSteps(log)
				}
			}(reports[i], name)
		}
		wait.Wait()
		for _, g := range []string{"structural", "api"} {
			if err := runLogged(root, filepath.Join(scratch, g+".log"), "python3", "tools/gates.py", "--gate", g); err != nil {
				fmt.Fprintf(stderr, "%s gate failed: see %s\n", g, filepath.Join(scratch, g+".log"))
				failed = true
			}
		}
	}
	for _, rep := range reports {
		if len(rep.Problems) > 0 || rep.Checks == "fail" {
			failed = true
		}
	}
	summary := map[string]any{"packages": reports, "emitSeconds": int(emitted.Seconds()),
		"totalSeconds": int(time.Since(started).Seconds()), "logs": scratch}
	text, _ := json.MarshalIndent(summary, "", " ")
	fmt.Fprintln(stdout, string(text))
	if failed {
		return 1
	}
	return 0
}

// failedSteps names the definition-of-done steps a gates.py --json report marks neither pass nor skip.
func failedSteps(path string) []string {
	text, err := os.ReadFile(path)
	if err != nil {
		return []string{err.Error()}
	}
	start, end := bytes.IndexByte(text, '{'), bytes.LastIndexByte(text, '}')
	if start < 0 || end < start {
		return []string{"no report"}
	}
	var report struct {
		Steps []map[string]any `json:"steps"`
	}
	if json.Unmarshal(text[start:end+1], &report) != nil {
		return []string{"unreadable report"}
	}
	var out []string
	for _, step := range report.Steps {
		if status, _ := step["status"].(string); status != "pass" && status != "skip" {
			name, _ := step["step"].(string)
			if name == "" {
				name, _ = step["name"].(string)
			}
			detail := ""
			if messages, ok := step["messages"].([]any); ok && len(messages) > 0 {
				detail, _ = messages[0].(string)
			}
			out = append(out, strings.TrimSpace(name+": "+detail))
		}
	}
	return out
}
