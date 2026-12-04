// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"flint/tools/porter/internal/ir"
)

const usage = `usage:
  flint-porter analysis --jtree DIR [--api DIR] [--mode library|app] [--k N|inf] [-j N] [--lower] [--verify-ir]
                        [--dump-ir P|all]... [--output DIR] [--report FILE] [--hierarchy-report FILE] [--precision]
  flint-porter analysis --golden [DIR] [--update]
`

// PrecisionKs are the cutoffs of the precision table (graalvm-design.md section 5.2): 0 is RTA-equivalent, inf no
// saturation.
var PrecisionKs = []int{0, 1, 4, 16, 20, 64, -1}

func kName(k int) string {
	if k < 0 {
		return "inf"
	}
	return strconv.Itoa(k)
}

// Main is flint-porter's analysis subcommand: the pipeline load, world, hierarchy, pta (with --lower, the lowering
// and the census after it) over a jtree directory, its report, timing and memory; or the analysis golden runner.
func Main(args []string, root string, stdout, stderr io.Writer) int {
	fail := func(format string, a ...any) int {
		fmt.Fprint(stderr, usage)
		fmt.Fprintf(stderr, "flint-porter analysis: error: "+format+"\n", a...)
		return 2
	}
	opts := Options{Mode: "library", K: DefaultK}
	var jtreeDir, output, api, report, hierReport, golden string
	var dumps []string
	verify, lower, precision, update, goldenMode := false, false, false, false, false
	takes := map[string]bool{"--jtree": true, "--api": true, "--mode": true, "--k": true, "-j": true, "--jobs": true,
		"--dump-ir": true, "--output": true, "--report": true, "--hierarchy-report": true}
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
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
		case "--api":
			api = value
		case "--mode":
			opts.Mode = value
		case "--k":
			if value == "inf" {
				opts.K = -1
			} else if k, err := strconv.Atoi(value); err == nil && k >= 0 {
				opts.K = k
			} else {
				return fail("--k %s: a cutoff (0 or more) or inf", value)
			}
		case "-j", "--jobs":
			n, err := strconv.Atoi(value)
			if err != nil || n < 1 {
				return fail("%s %s: a worker count", name, value)
			}
			opts.Workers = n
		case "--dump-ir":
			dumps = append(dumps, value)
		case "--output":
			output = value
		case "--report":
			report = value
		case "--hierarchy-report":
			hierReport = value
		case "--verify-ir":
			verify = true
		case "--lower":
			lower = true
		case "--precision":
			precision = true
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
			golden = filepath.Join(root, "tools", "porter", "testdata", "analysis")
		}
		results, err := RunGolden(golden, update)
		if err != nil {
			fmt.Fprintln(stderr, "error:", err)
			return 1
		}
		status := 0
		for _, r := range results {
			switch {
			case update:
				fmt.Fprintf(stdout, "%s: written\n", r.Case)
			case len(r.Diffs) == 0:
				fmt.Fprintf(stdout, "%s: ok\n", r.Case)
			default:
				status = 1
				for _, d := range r.Diffs {
					fmt.Fprintf(stdout, "%s: %s\n", r.Case, d)
				}
			}
		}
		return status
	}
	if jtreeDir == "" {
		return fail("--jtree or --golden is required")
	}
	if len(dumps) > 0 && output == "" {
		return fail("--dump-ir needs --output")
	}
	if api == "" {
		api = filepath.Join(root, "api")
	}
	if opts.Workers == 0 {
		opts.Workers = SessionOf(&ir.State{}).Opts.Workers
	}
	start := time.Now()
	inputs, err := ir.ReadJTreeDir(jtreeDir)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	read := time.Since(start)
	passes := []string{ir.LoadName, ir.WorldName, HierarchyName}
	if opts.Mode == "library" {
		passes = append(passes, PTAName)
	}
	if lower {
		passes = append(passes, ir.SelectName, ir.PlaceName, ir.TypesName, ir.MembersName, ir.ConstantsName,
			ir.DesugarName, ir.ConvertName, ir.OperatorsName, ir.CallsName, ir.NullsName, ir.ArraysName, ir.ControlName,
			ir.OrderName, ir.PendingName, CensusName, ir.AttrsName)
	}
	st := &ir.State{JTree: inputs, API: api}
	sess := SessionOf(st)
	sess.Opts = opts
	start = time.Now()
	if _, err := Registry().Run(st, ir.Options{Passes: passes, Initial: []string{"jtree"}, Verify: verify,
		Dump: dumps, DumpDir: output}); err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	total := time.Since(start)
	doc := sess.Doc(st.Corpus)
	if precision && sess.R != nil {
		doc.Precision = nil
		for _, k := range PrecisionKs {
			t0 := time.Now()
			r := solve(sess.U, sess.Tmpls, k)
			row := r.PrecisionRow(kName(k))
			doc.Precision = append(doc.Precision, row)
			fmt.Fprintf(stdout, "precision k=%s solved in %s\n", kName(k), time.Since(t0).Round(time.Millisecond))
		}
	}
	if report != "" {
		data, err := doc.Marshal()
		if err == nil {
			err = os.WriteFile(report, data, 0o644)
		}
		if err != nil {
			fmt.Fprintln(stderr, "error:", err)
			return 1
		}
	}
	if hierReport != "" && sess.U != nil {
		data, err := MarshalHierarchy(sess.U.HierarchyReport())
		if err == nil {
			err = os.WriteFile(hierReport, data, 0o644)
		}
		if err != nil {
			fmt.Fprintln(stderr, "error:", err)
			return 1
		}
	}
	sess.print(stdout, doc, read, total)
	return 0
}

// CorpusDigest is the digest of the corpus's inputs (I10): the facts hold under it.
func CorpusDigest(c *ir.Corpus) string {
	h := sha256.New()
	for _, in := range c.Header.Inputs {
		fmt.Fprintf(h, "%s %s\n", in.Path, in.SHA256)
	}
	return hex.EncodeToString(h.Sum(nil))
}

// Doc is the session's analysis.json.
func (s *Session) Doc(c *ir.Corpus) *Doc {
	d := &Doc{Schema: AnalysisSchema, Corpus: CorpusDigest(c), Mode: s.Opts.Mode, K: kName(s.Opts.K)}
	if s.U == nil {
		return d
	}
	d.Universe = Counts(s.U, s.Tmpls)
	if s.R == nil {
		return d
	}
	d.Solver, d.Facts, d.Reach = s.R.Stats, s.Facts, s.R.ReachSets()
	d.Precision = []Precision{s.R.PrecisionRow(kName(s.Opts.K))}
	d.Census = s.R.Census(s.Lowering)
	d.Edges = s.R.ModuleEdges()
	d.CallGraph = s.R.CallGraph()
	d.Saturation = s.R.SaturationByType(40)
	return d
}

func mb(b uint64) string { return fmt.Sprintf("%.0f MB", float64(b)/(1<<20)) }

func (s *Session) print(w io.Writer, d *Doc, read, total time.Duration) {
	ms := func(d time.Duration) string { return d.Round(time.Millisecond).String() }
	analysis := s.Timing["hierarchy"] + s.Timing["construct"] + s.Timing["solve"] + s.Timing["facts"]
	fmt.Fprintf(w, "corpus %s, mode %s, k %s, %d workers\n", d.Corpus[:16], d.Mode, d.K, s.Opts.Workers)
	fmt.Fprintf(w, "time: read %s, pipeline %s; analysis %s (hierarchy %s, construct %s, solve %s, facts %s)\n",
		ms(read), ms(total), ms(analysis), ms(s.Timing["hierarchy"]), ms(s.Timing["construct"]), ms(s.Timing["solve"]),
		ms(s.Timing["facts"]))
	if s.Heap.Base > 0 {
		fmt.Fprintf(w, "heap: %s live with the corpus loaded; the analysis allocated %s in all (the bound on its growth), "+
			"peaked %s above the start in use, left %s live (+%s)\n", mb(s.Heap.Base), mb(s.Heap.Allocated),
			mb(s.Heap.PeakAbove), mb(s.Heap.End), mb(s.Heap.End-s.Heap.Base))
	}
	u := d.Universe
	fmt.Fprintf(w, "universe: %d types (%d corpus, %d external, %d array, %d lambda), %d methods (%d bodies), "+
		"%d fields; templates %d flows, %d edges, %d invokes\n", u.Types, u.CorpusTypes, u.ExternalTypes,
		u.ArrayTypes, u.LambdaTypes, u.Methods, u.Bodies, u.Fields, u.TemplateFlows, u.TemplateEdges, u.Invokes)
	if s.R == nil {
		return
	}
	st := d.Solver
	fmt.Fprintf(w, "solver: %d flows, %d use edges, %d observers, %d invokes, %d saturated invokes; %d saturated "+
		"and %d open flows\n", st.Flows, st.Uses, st.Observers, st.Invokes, st.SatInvokes, st.Saturated, st.Open)
	r := d.Reach
	fmt.Fprintf(w, "reach: %d entries, %d methods reached, %d unreachable, %d types reached, %d instantiated, "+
		"fields %d read / %d written\n", r.Entries, r.Methods, len(r.Unreachable), r.Types, r.Instantiated,
		r.FieldsRead, r.FieldsWritten)
	f := d.Facts
	fmt.Fprintf(w, "facts: %d nodes (exact %d, types %d, sat %d, open %d, null %d, empty %d; nonnull %d; calls %d; "+
		"unreachable %d)\n", f.Nodes, f.Exact, f.Types, f.Saturated, f.Open, f.NullOnly, f.Empty, f.NonNull, f.Calls,
		f.Unreachable)
	fmt.Fprintf(w, "precision:\n  %-4s %8s %8s %8s %8s %8s %8s %8s %8s %8s %8s\n", "k", "reached", "virtual",
		"devirt", "unknown", "casts", "decided", "instof", "decided", "derefs", "nonnull")
	for _, p := range d.Precision {
		fmt.Fprintf(w, "  %-4s %8d %8d %8d %8d %8d %8d %8d %8d %8d %8d\n", p.K, p.ReachedMethods, p.VirtualSites,
			p.Devirtualizable, p.UnknownSites, p.Casts, p.CastsDecided, p.InstanceOfs, p.InstanceOfsDecided,
			p.NullChecks, p.NullChecksRemoved)
	}
	fmt.Fprintf(w, "module edges: %d\n", len(d.Edges))
	fmt.Fprintln(w, "census (by public entries reaching):")
	for i, c := range d.Census {
		if i == 15 {
			break
		}
		fmt.Fprintf(w, "  %6d entries %5d members  [%s] %s\n", c.Entries, c.Members, c.Layer, c.Feature)
	}
}
