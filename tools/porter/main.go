// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Command flint-porter is the mechanical Java-to-D porter's skeleton mode: tools/port-spring/skeletons.py in Go,
// with byte-identical output (--yield, --render, --emit) and the helper, describe and compile runs in parallel.
//
//	flint-porter --helper H --cache C --yield [--predict] [--project P] [--json F]
//	flint-porter --helper H --cache C --render TYPE
//	flint-porter --helper H --cache C --emit PKG_OR_TYPE... (--output DIR | --in-place) [--strip-pending]
//	flint-porter --helper H --cache C --new-packages JAVA_PACKAGE_PREFIX|all... [--dry-run]
//	flint-porter --sync-packages DUB_PACKAGE... [--audit DEFINITION_OF_DONE_REPORT]
//	flint-porter --helper H --cache C --emit PKG... (--output DIR | --in-place) [--strip-pending]
//	             [--translate-bodies | --oracle [--tv]]
//	flint-porter --helper H --cache C --pipeline --emit PKG... [--oracle [--tv]] [--jobs N] [--commit MESSAGE]
//	flint-porter --helper H --cache C --body-yield [--unlock] [--project P] [--json F]
//	flint-porter ir --jtree DIR [--passes P,...] [--stop-after P] [--dump-ir P|all --output DIR] [--verify-ir]
//	flint-porter ir --golden [DIR] [--update]
//	flint-porter compile-library --jtree DIR --out DIR [--prefix flint.jdk] [--census FILE]
//	flint-porter tv [--opt none|all|PASS,...] [--only FILE]... [--audit-inputs] [--keep DIR]
//
// The repository is the checkout that holds the binary (.flint/bin/flint-porter), or FLINT_ROOT when set.
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime/pprof"

	"flint/tools/porter/internal/analysis"
	"flint/tools/porter/internal/buildinit"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/porter"
	"flint/tools/porter/internal/tables"
)

// root finds the checkout: FLINT_ROOT, else the nearest parent of the executable (then of the working directory)
// holding api/upstreams.json.
func root() (string, error) {
	if r := os.Getenv("FLINT_ROOT"); r != "" {
		return filepath.EvalSymlinks(r)
	}
	var starts []string
	if exe, err := os.Executable(); err == nil {
		if resolved, err := filepath.EvalSymlinks(exe); err == nil {
			starts = append(starts, filepath.Dir(resolved))
		}
	}
	if wd, err := os.Getwd(); err == nil {
		starts = append(starts, wd)
	}
	for _, dir := range starts {
		for d := dir; ; d = filepath.Dir(d) {
			if _, err := os.Stat(filepath.Join(d, "api", "upstreams.json")); err == nil {
				return filepath.EvalSymlinks(d)
			}
			if filepath.Dir(d) == d {
				break
			}
		}
	}
	return "", fmt.Errorf("no Flint checkout (api/upstreams.json) above the executable or the working directory; set FLINT_ROOT")
}

func main() {
	r, err := root()
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(2)
	}
	tables.SetRoot(r) // the rule tables (api/compiler) come from the same checkout
	if len(os.Args) > 1 && os.Args[1] == "ir" {
		os.Exit(ir.MainWith(os.Args[2:], r, os.Stdout, os.Stderr, analysis.Registry()))
	}
	if len(os.Args) > 1 && os.Args[1] == "analysis" {
		os.Exit(analysis.Main(os.Args[2:], r, os.Stdout, os.Stderr))
	}
	if len(os.Args) > 1 && os.Args[1] == "compile-library" {
		os.Exit(porter.LibraryMain(os.Args[2:], r, os.Stdout, os.Stderr))
	}
	if len(os.Args) > 1 && os.Args[1] == "init-plan" {
		os.Exit(buildinit.Main(os.Args[2:], r, os.Stdout, os.Stderr, porter.LibraryNamesFor(r)))
	}
	if path := os.Getenv("FLINT_PORTER_CPUPROFILE"); path != "" {
		f, err := os.Create(path)
		if err == nil && pprof.StartCPUProfile(f) == nil {
			status := porter.Main(os.Args[1:], r, os.Stdout, os.Stderr)
			pprof.StopCPUProfile()
			f.Close()
			os.Exit(status)
		}
	}
	os.Exit(porter.Main(os.Args[1:], r, os.Stdout, os.Stderr))
}
