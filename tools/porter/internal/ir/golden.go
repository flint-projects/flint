// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"bytes"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// The golden runner (compiler-ir.md 5.4). The data is language-neutral, so the Flint port (ADR-037) runs the same
// suite and must produce the same bytes:
//
//	<root>/schema/kinds.json          the node set (KindsFile)
//	<root>/cases/<case>/case.json     flint.fir-case/1: the pass list
//	<root>/cases/<case>/java/...      the Java sources, for people (the runner doesn't read them)
//	<root>/cases/<case>/jtree/...     the javac plugin's flint.jtree/1 files, checked in so no JDK is needed
//	<root>/cases/<case>/api/...       the API data the world pass reads (upstreams.json, upstream/, <repo>/mapping.json)
//	<root>/cases/<case>/decls.json    flint.fir-decls/1: the declaration facts the body passes read until B3 (B4)
//	<root>/cases/<case>/ir/NN-<pass>/ corpus.json, world.json and <unit>.json after each pass
//
// Each case runs its passes with the invariant checker on and a dump after every pass, and the dumps must equal the
// expected files byte for byte. --update rewrites the expected files for review; no gate runs it.

// CaseSchema is case.json's schema id.
const CaseSchema = "flint.fir-case/1"

// Case is case.json.
type Case struct {
	Schema string   `json:"schema"`
	Passes []string `json:"passes"`
}

// KindsFile is the node set's language-neutral copy, relative to the golden root.
const KindsFile = "schema/kinds.json"

// KindsDoc is the content of KindsFile.
type KindsDoc struct {
	Schema string     `json:"schema"`
	Minor  int        `json:"minor,omitempty"`
	Common []string   `json:"common"`
	Kinds  []KindSpec `json:"kinds"`
}

// KindsJSON is KindsFile's canonical bytes.
func KindsJSON() ([]byte, error) {
	return Marshal(&KindsDoc{Schema: Schema, Minor: Minor, Common: commonFields, Kinds: Kinds})
}

// ReadJTreeDir reads every *.jtree.json under dir, with paths relative to dir.
func ReadJTreeDir(dir string) ([]JTreeInput, error) {
	var out []JTreeInput
	err := filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".jtree.json") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(dir, path)
		in, err := NewJTreeInput(filepath.ToSlash(rel), data)
		if err != nil {
			return err
		}
		out = append(out, in)
		return nil
	})
	if err == nil && len(out) == 0 {
		err = fmt.Errorf("%s: no .jtree.json files", dir)
	}
	return out, err
}

// GoldenResult is one case's outcome: the files that differ, are missing or are extra (none when it passes).
type GoldenResult struct {
	Case  string
	Diffs []string
}

// RunGolden runs every case under root and compares (or, with update, rewrites) the expected files.
func RunGolden(root string, r *Registry, update bool) ([]GoldenResult, error) {
	var results []GoldenResult
	kinds, err := KindsJSON()
	if err != nil {
		return nil, err
	}
	kindsRes := GoldenResult{Case: KindsFile}
	kindsPath := filepath.Join(root, filepath.FromSlash(KindsFile))
	if update {
		if err := os.MkdirAll(filepath.Dir(kindsPath), 0o755); err != nil {
			return nil, err
		}
		if err := os.WriteFile(kindsPath, kinds, 0o644); err != nil {
			return nil, err
		}
	} else if have, err := os.ReadFile(kindsPath); err != nil || !bytes.Equal(have, kinds) {
		kindsRes.Diffs = append(kindsRes.Diffs, "differs from the node set in tools/porter/internal/ir/kinds.go")
	}
	results = append(results, kindsRes)

	entries, err := os.ReadDir(filepath.Join(root, "cases"))
	if err != nil {
		return nil, err
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		res, err := runCase(filepath.Join(root, "cases", e.Name()), r, update)
		if err != nil {
			return nil, fmt.Errorf("case %s: %w", e.Name(), err)
		}
		res.Case = e.Name()
		results = append(results, res)
	}
	return results, nil
}

func runCase(dir string, r *Registry, update bool) (GoldenResult, error) {
	var res GoldenResult
	data, err := os.ReadFile(filepath.Join(dir, "case.json"))
	if err != nil {
		return res, err
	}
	var c Case
	if err := Unmarshal(data, &c); err != nil {
		return res, fmt.Errorf("case.json: %w", err)
	}
	if c.Schema != CaseSchema {
		return res, fmt.Errorf("case.json: schema %q, want %q", c.Schema, CaseSchema)
	}
	inputs, err := ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		return res, err
	}
	out, err := os.MkdirTemp("", "fir-golden-")
	if err != nil {
		return res, err
	}
	defer os.RemoveAll(out)
	st := &State{JTree: inputs}
	if fi, err := os.Stat(filepath.Join(dir, "api")); err == nil && fi.IsDir() {
		st.API = filepath.Join(dir, "api")
	}
	if _, err := os.Stat(filepath.Join(dir, "inputs.json")); err == nil {
		if st.Inputs, err = ReadInputs(filepath.Join(dir, "inputs.json")); err != nil {
			return res, err
		}
	}
	if _, err := os.Stat(filepath.Join(dir, "decls.json")); err == nil {
		decls, err := ReadDecls(filepath.Join(dir, "decls.json"))
		if err != nil {
			return res, err
		}
		if st.Inputs != nil {
			st.Calls = decls.(Calls) // the declaration passes give the rest of the facts
		} else {
			st.Decls = decls
		}
	}
	if _, err := r.Run(st, Options{Passes: c.Passes, Initial: []string{"jtree"}, Dump: []string{DumpAll},
		DumpDir: out, Verify: true}); err != nil {
		return res, err
	}
	want := filepath.Join(dir, "ir")
	if update {
		if err := os.RemoveAll(want); err != nil {
			return res, err
		}
		return res, copyTree(out, want)
	}
	res.Diffs, err = compareTrees(want, out)
	return res, err
}

// files lists the regular files under dir by '/'-separated relative path.
func files(dir string) (map[string][]byte, error) {
	out := map[string][]byte{}
	err := filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(dir, path)
		out[filepath.ToSlash(rel)] = data
		return nil
	})
	return out, err
}

func compareTrees(want, got string) ([]string, error) {
	w, err := files(want)
	if err != nil {
		return nil, err
	}
	g, err := files(got)
	if err != nil {
		return nil, err
	}
	var diffs []string
	for name, data := range w {
		have, ok := g[name]
		switch {
		case !ok:
			diffs = append(diffs, name+": expected, not produced")
		case !bytes.Equal(have, data):
			diffs = append(diffs, fmt.Sprintf("%s: differs at byte %d", name, firstDifference(have, data)))
		}
	}
	for name := range g {
		if _, ok := w[name]; !ok {
			diffs = append(diffs, name+": produced, not expected")
		}
	}
	sort.Strings(diffs)
	return diffs, nil
}

func copyTree(from, to string) error {
	fs, err := files(from)
	if err != nil {
		return err
	}
	for name, data := range fs {
		path := filepath.Join(to, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(path, data, 0o644); err != nil {
			return err
		}
	}
	return nil
}
