// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"testing"
)

// The golden cases live in tools/porter/testdata/buildinit/<case>: java/ (the sources), jtree/ (recorded with the
// pinned javac plugin) and case.json (flint.init-case/1: a doc line and policy additions). Without a JVM the run's
// plan, snapshot and D forms are plan-sim.expected, snapshot-sim.expected and forms-sim.d.expected; with the pinned
// Temurin, plan.expected and snapshot.expected. FLINT_INIT_UPDATE=1 rewrites them.

const goldenDir = "../../testdata/buildinit"

type initCase struct {
	Schema string `json:"schema"`
	Doc    string `json:"doc"`
	Policy struct {
		Pure       []string `json:"pure"`
		DropUnsafe []string `json:"dropUnsafe"`
	} `json:"policy"`
}

func goldenCases(t *testing.T) []string {
	entries, err := os.ReadDir(goldenDir)
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for _, e := range entries {
		if e.IsDir() {
			out = append(out, e.Name())
		}
	}
	sort.Strings(out)
	if len(out) == 0 {
		t.Fatal("no golden cases")
	}
	return out
}

func loadCase(t *testing.T, name string) (*Result, *Policy, string) {
	t.Helper()
	dir := filepath.Join(goldenDir, name)
	data, err := os.ReadFile(filepath.Join(dir, "case.json"))
	if err != nil {
		t.Fatal(err)
	}
	var c initCase
	if err := json.Unmarshal(data, &c); err != nil || c.Schema != "flint.init-case/1" {
		t.Fatalf("%s: case.json: %v", name, err)
	}
	pol, err := ReadPolicy("../../../../api/compiler/init-policy.json")
	if err != nil {
		t.Fatal(err)
	}
	pol.Pure.Methods = append(pol.Pure.Methods, c.Policy.Pure...)
	var keep []string
	for _, u := range pol.Unsafe.Methods {
		if !contains(c.Policy.DropUnsafe, u) {
			keep = append(keep, u)
		}
	}
	pol.Unsafe.Methods = keep
	return nil, pol, dir
}

func runCase(t *testing.T, name string, o Options) *Result {
	t.Helper()
	_, pol, dir := loadCase(t, name)
	corpus, _, err := LoadCorpus(filepath.Join(dir, "jtree"), "")
	if err != nil {
		t.Fatal(err)
	}
	r, err := Run(corpus, pol, o)
	if err != nil {
		t.Fatal(err)
	}
	return r
}

func compareGolden(t *testing.T, path string, got []byte) {
	t.Helper()
	if os.Getenv("FLINT_INIT_UPDATE") != "" {
		if err := os.WriteFile(path, got, 0o644); err != nil {
			t.Fatal(err)
		}
		return
	}
	want, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("%v (FLINT_INIT_UPDATE=1 writes it)", err)
	}
	if string(want) != string(got) {
		t.Errorf("%s differs:\n--- got\n%s", path, got)
	}
}

func canonical(t *testing.T, v any) []byte {
	data, err := json.MarshalIndent(v, "", " ")
	if err != nil {
		t.Fatal(err)
	}
	return append(data, '\n')
}

func formsText(forms map[string]*ModuleForms) []byte {
	var names []string
	for k := range forms {
		names = append(names, k)
	}
	sort.Strings(names)
	var b strings.Builder
	for _, k := range names {
		b.WriteString(forms[k].Text())
		b.WriteString("\n")
	}
	return []byte(b.String())
}

// TestGoldenSimulator runs every case through classification and tier 1 only: deterministic, no JVM.
func TestGoldenSimulator(t *testing.T) {
	for _, name := range goldenCases(t) {
		t.Run(name, func(t *testing.T) {
			r := runCase(t, name, Options{})
			forms := r.Emit(JavaNames{r.Index})
			dir := filepath.Join(goldenDir, name)
			compareGolden(t, filepath.Join(dir, "plan-sim.expected"), canonical(t, r.Plan))
			compareGolden(t, filepath.Join(dir, "snapshot-sim.expected"), canonical(t, r.Snapshot))
			compareGolden(t, filepath.Join(dir, "forms-sim.d.expected"), formsText(forms))
		})
	}
}

// temurin is the pinned JDK, or "" when the API cache lacks it.
func temurin() string {
	home, _ := os.UserHomeDir()
	java := filepath.Join(home, ".flint", "cache", "api", TemurinJava)
	if _, err := os.Stat(filepath.Join(java, "bin", "javac")); err != nil {
		return ""
	}
	return java
}

// TestGoldenTemurin runs every case through tier 2 (with the perturbation and order runs) on the pinned Temurin.
func TestGoldenTemurin(t *testing.T) {
	java := temurin()
	if java == "" {
		t.Skip("no pinned Temurin in the API cache")
	}
	for _, name := range goldenCases(t) {
		t.Run(name, func(t *testing.T) {
			dir := filepath.Join(goldenDir, name)
			classes := t.TempDir()
			sources, _ := filepath.Glob(filepath.Join(dir, "java", "binit", "*.java"))
			args := append([]string{"--release", "21", "-proc:none", "-d", classes}, sources...)
			if out, err := exec.Command(filepath.Join(java, "bin", "javac"), args...).CombinedOutput(); err != nil {
				t.Fatalf("javac: %v\n%s", err, out)
			}
			r := runCase(t, name, Options{Temurin: true, Java: java, Scratch: t.TempDir(), ClassPath: classes})
			r.Emit(JavaNames{r.Index})
			compareGolden(t, filepath.Join(dir, "plan.expected"), canonical(t, r.Plan))
			compareGolden(t, filepath.Join(dir, "snapshot.expected"), canonical(t, r.Snapshot))
		})
	}
}
