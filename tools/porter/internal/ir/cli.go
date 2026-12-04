// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const usage = `usage:
  flint-porter ir --jtree DIR [--passes P,...] [--stop-after P] [--disable-pass P]... [--verify-ir]
                  [--dump-ir P|all]... [--output DIR] [--api DIR] [--elements-report FILE]
  flint-porter ir --golden [DIR] [--update]
`

// Main is flint-porter's ir subcommand: run the FIR pipeline over a jtree directory, or the golden runner (DIR
// defaults to tools/porter/testdata/ir under the checkout root).
func Main(args []string, root string, stdout, stderr io.Writer) int {
	return MainWith(args, root, stdout, stderr, Default())
}

// MainWith is Main over a registry of passes: flint-porter's own adds the analysis passes (internal/analysis), which
// depend on this package.
func MainWith(args []string, root string, stdout, stderr io.Writer, reg *Registry) int {
	fail := func(format string, a ...any) int {
		fmt.Fprint(stderr, usage)
		fmt.Fprintf(stderr, "flint-porter ir: error: "+format+"\n", a...)
		return 2
	}
	var o Options
	var jtreeDir, output, golden, api, report string
	passes, verify, update, goldenMode := "load", false, false, false
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		takes := map[string]bool{"--jtree": true, "--passes": true, "--stop-after": true, "--disable-pass": true,
			"--dump-ir": true, "--output": true, "--api": true, "--elements-report": true}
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
		case "--api":
			api = value
		case "--elements-report":
			report = value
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
		results, err := RunGolden(golden, reg, update)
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
	if api == "" {
		api = filepath.Join(root, "api")
	}
	st := &State{JTree: inputs, API: api}
	ran, err := reg.Run(st, o)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	world, err := Marshal(&st.Corpus.World)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	sum := sha256.Sum256(world)
	fmt.Fprintf(stdout, "passes %s: %d units, %d world symbols, stage %s, world sha256 %s\n", strings.Join(ran, ","),
		len(st.Corpus.Units), len(st.Corpus.World.Symbols), st.Corpus.Header.Stage, hex.EncodeToString(sum[:]))
	if e := st.Elements; e != nil {
		spelled := 0
		for _, list := range e.Spelled {
			spelled += len(list)
		}
		fmt.Fprintf(stdout, "elements: %d manifest types, %d of %d manifest members matched, %d unmatched, "+
			"%d ambiguous; %d spelled by rule, %d in local classes\n", e.ManifestTypes, e.Matched, e.ManifestMembers,
			len(e.Unmatched), len(e.Ambiguous), spelled, e.Local)
	}
	if report != "" {
		if st.Elements == nil {
			return fail("--elements-report needs the world pass")
		}
		data, err := json.MarshalIndent(st.Elements, "", " ")
		if err == nil {
			err = os.WriteFile(report, append(data, '\n'), 0o644)
		}
		if err != nil {
			fmt.Fprintln(stderr, "error:", err)
			return 1
		}
	}
	return 0
}
