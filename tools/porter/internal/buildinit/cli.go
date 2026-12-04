// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

const usage = `usage:
  flint-porter init-plan --jtree DIR [--out DIR] [--policy FILE] [--java DIR] [--no-temurin] [--readers FILE]
                         [--emit-d DIR [--names FILE | --library]]

Classifies every class of the jtree corpus with a static initializer (build or runtime, rules S1-S10), evaluates
the build classes (tier 1 simulator, tier 2 Temurin with a perturbation run), and writes init-plan.json
(flint.init-plan/1) and snapshot.json (flint.snapshot/1) into --out. --java is the pinned Temurin's directory
(default: the API cache's temurin-jdk-21.0.13+9); --no-temurin stops after the simulator (values unchecked).
--readers FILE (lines "<reader element>\t<field name>") re-measures pending static-final readers by form.
--emit-d DIR writes each D module's snapshot declarations (S1, S2) for the compiled tree, as text and as
forms.json (members per class, the holder, imports); --names FILE (flint.init-names/1) spells them as the tree does,
--library spells them as the whole-library compile of the same corpus declares them (and writes --out/names.json).
`

// LibraryNames supplies the whole-library compile's names for a jtree corpus (the porter package's
// LibraryNamesFor: buildinit can't import it).
type LibraryNames func(jtree string) (Names, error)

// Main is flint-porter's init-plan subcommand; library is the hook --library uses (nil: unavailable).
func Main(args []string, root string, stdout, stderr io.Writer, library LibraryNames) int {
	fail := func(format string, a ...any) int {
		fmt.Fprint(stderr, usage)
		fmt.Fprintf(stderr, "flint-porter init-plan: error: "+format+"\n", a...)
		return 2
	}
	var jtreeDir, out, policyPath, java, readers, emitD, namesPath string
	temurin, useLibrary := true, false
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		takes := map[string]bool{"--jtree": true, "--out": true, "--policy": true, "--java": true, "--readers": true,
			"--emit-d": true, "--names": true}
		if takes[name] && !inline {
			if i+1 >= len(args) {
				return fail("argument %s: expected one argument", name)
			}
			i++
			value = args[i]
		}
		switch name {
		case "--jtree":
			jtreeDir = value
		case "--out":
			out = value
		case "--policy":
			policyPath = value
		case "--java":
			java = value
		case "--readers":
			readers = value
		case "--emit-d":
			emitD = value
		case "--names":
			namesPath = value
		case "--no-temurin":
			temurin = false
		case "--library":
			useLibrary = true
		default:
			return fail("unrecognized argument %s", args[i])
		}
	}
	if jtreeDir == "" {
		return fail("--jtree is required")
	}
	if policyPath == "" {
		policyPath = filepath.Join(root, "api", "compiler", "init-policy.json")
	}
	if java == "" {
		home, _ := os.UserHomeDir()
		java = filepath.Join(home, ".flint", "cache", "api", "temurin-jdk-21.0.13+9")
	}
	errorf := func(err error) int {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	pol, err := ReadPolicy(policyPath)
	if err != nil {
		return errorf(err)
	}
	corpus, digest, err := LoadCorpus(jtreeDir, filepath.Join(root, "api"))
	if err != nil {
		return errorf(err)
	}
	r, err := Run(corpus, pol, Options{Temurin: temurin, Java: java, Scratch: out, Log: func(s string) {
		fmt.Fprintln(stderr, s)
	}})
	if err != nil {
		return errorf(err)
	}
	if emitD != "" {
		var names Names
		if useLibrary {
			if library == nil {
				return fail("--library: no whole-library compile in this build")
			}
			n, err := library(jtreeDir)
			if err != nil {
				return errorf(err)
			}
			if nf, ok := n.(*NamesFile); ok {
				nf.Plain = JavaNames{r.Index}
				if out != "" {
					if err := os.MkdirAll(out, 0o755); err != nil {
						return errorf(err)
					}
					if err := writeJSON(filepath.Join(out, "names.json"), nf); err != nil {
						return errorf(err)
					}
				}
			}
			names = n
		}
		if namesPath != "" {
			nf := &NamesFile{Plain: JavaNames{r.Index}}
			data, err := os.ReadFile(namesPath)
			if err == nil {
				err = json.Unmarshal(data, nf)
			}
			if err != nil || nf.Schema != "flint.init-names/1" {
				return errorf(fmt.Errorf("%s: want flint.init-names/1: %v", namesPath, err))
			}
			names = nf
		}
		forms := r.Emit(names) // D-form refusals demote fields to S3 before the plan is written
		if err := os.MkdirAll(emitD, 0o755); err != nil {
			return errorf(err)
		}
		if err := writeJSON(filepath.Join(emitD, "forms.json"), forms); err != nil {
			return errorf(err)
		}
		mods := map[string]string{}
		for k, m := range forms {
			mods[k] = m.Text()
		}
		keys := make([]string, 0, len(mods))
		for k := range mods {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for _, k := range keys {
			path := filepath.Join(emitD, strings.ReplaceAll(k, ".", "/")+".snapshot.d.txt")
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return errorf(err)
			}
			if err := os.WriteFile(path, []byte(mods[k]), 0o644); err != nil {
				return errorf(err)
			}
		}
		fmt.Fprintf(stdout, "emitted the snapshot declarations of %d modules into %s\n", len(mods), emitD)
	}
	r.Plan.Corpus = digest
	fmt.Fprintln(stdout, r.Plan.Summary())
	if out != "" {
		if err := os.MkdirAll(out, 0o755); err != nil {
			return errorf(err)
		}
		if err := writeJSON(filepath.Join(out, "init-plan.json"), r.Plan); err != nil {
			return errorf(err)
		}
		if r.Snapshot != nil {
			r.Snapshot.Corpus = digest
			if err := writeJSON(filepath.Join(out, "snapshot.json"), r.Snapshot); err != nil {
				return errorf(err)
			}
		}
	}
	if readers != "" {
		text, err := ReadersReport(r, readers)
		if err != nil {
			return errorf(err)
		}
		fmt.Fprint(stdout, text)
	}
	return 0
}

// LoadCorpus loads a jtree directory into a stage-J corpus (the load and world passes: the world gives element IDs)
// and its digest (sha256 over the inputs' paths and digests). api is the api/ directory the world pass reads.
func LoadCorpus(dir, api string) (*ir.Corpus, string, error) {
	inputs, err := ir.ReadJTreeDir(dir)
	if err != nil {
		return nil, "", err
	}
	st := &ir.State{JTree: inputs, API: api}
	passes := []string{"load", "world"}
	if api == "" {
		passes = passes[:1] // no element IDs (a golden case)
	}
	if _, err := ir.Default().Run(st, ir.Options{Passes: passes, Initial: []string{"jtree"}}); err != nil {
		return nil, "", err
	}
	h := sha256.New()
	for _, in := range st.Corpus.Header.Inputs {
		fmt.Fprintf(h, "%s %s\n", in.Path, in.SHA256)
	}
	return st.Corpus, hex.EncodeToString(h.Sum(nil)), nil
}

// writeJSON writes v as canonical JSON (sorted keys, two-space indentation, a final newline).
func writeJSON(path string, v any) error {
	data, err := json.MarshalIndent(v, "", " ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(data, '\n'), 0o644)
}
