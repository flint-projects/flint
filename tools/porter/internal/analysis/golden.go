// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"bytes"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"

	"flint/tools/porter/internal/ir"
)

// The analysis goldens, language-neutral as the IR's (compiler-ir.md 5.4):
//
//	<root>/cases/<case>/case.json        flint.fir-case/1: the pass list (analysis passes included)
//	<root>/cases/<case>/java/...         the Java sources, for people
//	<root>/cases/<case>/jtree/...        the javac plugin's flint.jtree/1 files
//	<root>/cases/<case>/api/...          the API data (optional: manifests, mappings, port plans, engine bindings)
//	<root>/cases/<case>/inputs.json      the declaration passes' inputs, decls.json the body passes' facts (as the
//	                                     IR goldens': optional)
//	<root>/cases/<case>/ir/NN-<pass>/    the corpus after each pass, facts included
//	<root>/cases/<case>/analysis.json    flint.fir-analysis/1 at the default cutoff
//	<root>/cases/<case>/hierarchy.json   flint.fir-hierarchy/1
//
// Each case runs with the invariant checker (I12 included) and must equal the expected files byte for byte.

// GoldenResult is one case's outcome.
type GoldenResult struct {
	Case  string
	Diffs []string
}

// RunGolden runs every case under root; update rewrites the expected files.
func RunGolden(root string, update bool) ([]GoldenResult, error) {
	entries, err := os.ReadDir(filepath.Join(root, "cases"))
	if err != nil {
		return nil, err
	}
	var out []GoldenResult
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		dir := filepath.Join(root, "cases", e.Name())
		got, err := RunCase(dir, 0)
		if err != nil {
			return nil, fmt.Errorf("case %s: %w", e.Name(), err)
		}
		res := GoldenResult{Case: e.Name()}
		want, err := expected(dir)
		if err != nil {
			return nil, err
		}
		if update {
			for name := range want {
				if err := os.Remove(filepath.Join(dir, filepath.FromSlash(name))); err != nil {
					return nil, err
				}
			}
			for name, data := range got {
				path := filepath.Join(dir, filepath.FromSlash(name))
				if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
					return nil, err
				}
				if err := os.WriteFile(path, data, 0o644); err != nil {
					return nil, err
				}
			}
		} else {
			res.Diffs = diff(want, got)
		}
		out = append(out, res)
	}
	return out, nil
}

// expected are a case's expected files: ir/ and the two reports.
func expected(dir string) (map[string][]byte, error) {
	out := map[string][]byte{}
	for _, name := range []string{"analysis.json", "hierarchy.json"} {
		if data, err := os.ReadFile(filepath.Join(dir, name)); err == nil {
			out[name] = data
		}
	}
	irDir := filepath.Join(dir, "ir")
	err := filepath.WalkDir(irDir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			if os.IsNotExist(err) {
				return nil
			}
			return err
		}
		if d.IsDir() {
			return nil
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

func diff(want, got map[string][]byte) []string {
	var out []string
	for name, data := range want {
		have, ok := got[name]
		switch {
		case !ok:
			out = append(out, name+": expected, not produced")
		case !bytes.Equal(have, data):
			out = append(out, name+": differs")
		}
	}
	for name := range got {
		if _, ok := want[name]; !ok {
			out = append(out, name+": produced, not expected")
		}
	}
	sort.Strings(out)
	return out
}

// RunCase runs one case with the given graph-construction workers (0: the default) and returns every file it
// produces, by path relative to the case.
func RunCase(dir string, workers int) (map[string][]byte, error) {
	data, err := os.ReadFile(filepath.Join(dir, "case.json"))
	if err != nil {
		return nil, err
	}
	var c ir.Case
	if err := ir.Unmarshal(data, &c); err != nil {
		return nil, fmt.Errorf("case.json: %w", err)
	}
	inputs, err := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		return nil, err
	}
	out, err := os.MkdirTemp("", "analysis-golden-")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(out)
	st := &ir.State{JTree: inputs}
	if fi, err := os.Stat(filepath.Join(dir, "api")); err == nil && fi.IsDir() {
		st.API = filepath.Join(dir, "api")
	}
	if _, err := os.Stat(filepath.Join(dir, "inputs.json")); err == nil {
		if st.Inputs, err = ir.ReadInputs(filepath.Join(dir, "inputs.json")); err != nil {
			return nil, err
		}
	}
	if _, err := os.Stat(filepath.Join(dir, "decls.json")); err == nil {
		if st.Decls, err = ir.ReadDecls(filepath.Join(dir, "decls.json")); err != nil {
			return nil, err
		}
	}
	sess := SessionOf(st)
	if workers > 0 {
		sess.Opts.Workers = workers
	}
	if _, err := Registry().Run(st, ir.Options{Passes: c.Passes, Initial: []string{"jtree"}, Dump: []string{ir.DumpAll},
		DumpDir: filepath.Join(out, "ir"), Verify: true}); err != nil {
		return nil, err
	}
	files := map[string][]byte{}
	err = filepath.WalkDir(out, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(out, path)
		files[filepath.ToSlash(rel)] = data
		return nil
	})
	if err != nil {
		return nil, err
	}
	if sess.U != nil {
		if files["analysis.json"], err = sess.Doc(st.Corpus).Marshal(); err != nil {
			return nil, err
		}
		if files["hierarchy.json"], err = MarshalHierarchy(sess.U.HierarchyReport()); err != nil {
			return nil, err
		}
	}
	return files, nil
}
