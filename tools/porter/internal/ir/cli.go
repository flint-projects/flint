// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"io"
	"path/filepath"
	"strings"
)

const usage = `usage:
  flint-porter ir --jtree DIR [--passes P,...] [--stop-after P] [--disable-pass P]... [--verify-ir]
                  [--dump-ir P|all]... [--output DIR]
  flint-porter ir --golden [DIR] [--update]
`

// Main is flint-porter's ir subcommand: run the FIR pipeline over a jtree directory, or the golden runner (DIR
// defaults to tools/porter/testdata/ir under the checkout root).
func Main(args []string, root string, stdout, stderr io.Writer) int {
	fail := func(format string, a ...any) int {
		fmt.Fprint(stderr, usage)
		fmt.Fprintf(stderr, "flint-porter ir: error: "+format+"\n", a...)
		return 2
	}
	var o Options
	var jtreeDir, output, golden string
	passes, verify, update, goldenMode := "load", false, false, false
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		takes := map[string]bool{"--jtree": true, "--passes": true, "--stop-after": true, "--disable-pass": true,
			"--dump-ir": true, "--output": true}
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
		case "--passes":
			passes = value
		case "--stop-after":
			o.StopAfter = value
		case "--disable-pass":
			o.Disable = append(o.Disable, value)
		case "--dump-ir":
			o.Dump = append(o.Dump, value)
		case "--output":
			output = value
		case "--verify-ir":
			verify = true
		case "--update":
			update = true
		case "--golden":
			goldenMode = true
			if inline {
				golden = value
			} else if i+1 < len(args) && !strings.HasPrefix(args[i+1], "--") {
				i++
				golden = args[i]
			}
		default:
			return fail("unrecognized argument %s", args[i])
		}
	}
	if goldenMode {
		if golden == "" {
			golden = filepath.Join(root, "tools", "porter", "testdata", "ir")
		}
		results, err := RunGolden(golden, Default(), update)
		if err != nil {
			fmt.Fprintln(stderr, "error:", err)
			return 1
		}
		status := 0
		for _, r := range results {
			if update {
				fmt.Fprintf(stdout, "%s: written\n", r.Case)
				continue
			}
			if len(r.Diffs) == 0 {
				fmt.Fprintf(stdout, "%s: ok\n", r.Case)
				continue
			}
			status = 1
			for _, d := range r.Diffs {
				fmt.Fprintf(stdout, "%s: %s\n", r.Case, d)
			}
		}
		return status
	}
	if jtreeDir == "" {
		return fail("--jtree or --golden is required")
	}
	inputs, err := ReadJTreeDir(jtreeDir)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	o.Passes, o.Initial, o.Verify, o.DumpDir = strings.Split(passes, ","), []string{"jtree"}, verify, output
	st := &State{JTree: inputs}
	ran, err := Default().Run(st, o)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	fmt.Fprintf(stdout, "passes %s: %d units, %d world symbols, stage %s\n", strings.Join(ran, ","),
		len(st.Corpus.Units), len(st.Corpus.World.Symbols), st.Corpus.Header.Stage)
	return 0
}
