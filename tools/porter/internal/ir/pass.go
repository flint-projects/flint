// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// State is what passes read and write: the jtree inputs and the corpus.
type State struct {
	JTree  []JTreeInput
	Corpus *Corpus
	API    string // the api/ directory the world pass reads (manifests, pins, mapping rows)

	Elements *ElementReport // what the world pass found

	// Decls are the declaration facts the body passes read (B4). After B3's declaration passes they are the IR's
	// own (DeclFacts); a golden case without them reads its decls.json, the porter's comparison bridge its
	// environment. Without any, every fact is refused.
	Decls Decls
	// Calls are the call facts the IR's own declaration facts don't give (DeclFacts.WithCalls): a golden case's
	// decls.json beside its inputs.json.
	Calls Calls

	// Inputs are what the declaration passes read beyond the corpus and the tables (B3): rows, plans, D facts of
	// hand-written bases, port:hand blocks and source facts. Without them every type is refused.
	Inputs DeclInputs
	// Declared is what the declaration passes decided beyond the corpus (the refused types).
	Declared  *DeclReport
	declState *declarer

	// Analysis is the analysis passes' session (tools/porter/internal/analysis, which depends on this package): its
	// options, its universe and its result, kept from one analysis pass to the next.
	Analysis any
	// Instances are the generic types' instantiation sets O4 reads (nil: CorpusInstances' over-approximation, until
	// the points-to analysis supplies them; graalvm-design.md G2, G7).
	Instances InstanceSets
}

func (s *State) decls() Decls {
	if s.Decls != nil {
		return s.Decls
	}
	if f := s.Facts(); f != nil {
		if s.Calls != nil {
			return f.WithCalls(s.Calls)
		}
		return f
	}
	return NoDecls{}
}

// Pass is one named pass (compiler-ir.md 2.1): it declares the artifacts it needs and gives ("jtree", "fir", or
// facts such as "world" or "types"), the passes it must follow when both run, and the stage it leaves the corpus in.
type Pass struct {
	Name    string
	Version int
	Stage   string   // the corpus's stage after the pass
	Needs   []string // artifacts that must exist before it runs
	Gives   []string // artifacts that exist after it runs
	After   []string // passes that must come earlier in the pipeline when both are in it
	Run     func(*State) error
	// Keeps declares that the pass never puts a new node in place of another (an analysis pass): the analysis
	// facts' inheritance (facts.go) needs no snapshot around it.
	Keeps bool
}

// Registry holds the known passes by name.
type Registry struct {
	passes map[string]*Pass
}

// NewRegistry registers passes; a duplicate name is an error.
func NewRegistry(passes ...*Pass) (*Registry, error) {
	r := &Registry{passes: map[string]*Pass{}}
	for _, p := range passes {
		if p.Name == "" || strings.ContainsAny(p.Name, "/ ,") {
			return nil, fmt.Errorf("pass name %q", p.Name)
		}
		if r.passes[p.Name] != nil {
			return nil, fmt.Errorf("pass %s registered twice", p.Name)
		}
		r.passes[p.Name] = p
	}
	return r, nil
}

// Default is the registry of the passes: load (B0), world (B1), the declaration passes select, place, types,
// members and constants (B3), and the body lowering's convert, operators, calls, control, pending and attrs (B4),
// nulls and order (B5), desugar and arrays (B6), and the optimizer pass O4 (compiler-ir.md 4.4).
func Default() *Registry {
	r, err := NewRegistry(append(DefaultPasses(), O4Pass)...)
	if err != nil {
		panic(err)
	}
	return r
}

// DefaultPasses are Default's passes, for a registry that adds its own (flint-porter's analysis passes).
func DefaultPasses() []*Pass {
	return []*Pass{LoadPass, WorldPass, SelectPass, PlacePass, TypesPass, MembersPass, ConstantsPass, DesugarPass,
		ConvertPass, OperatorsPass, CallsPass, NullsPass, ArraysPass, ControlPass, OrderPass, PendingPass, AttrsPass,
		InitFoldPass}
}

// DumpAll is the Dump value that dumps after every pass.
const DumpAll = "all"

// Options select and instrument one pipeline run.
type Options struct {
	Passes    []string // the pipeline, in order
	Initial   []string // artifacts that exist before the first pass (the jtree inputs: "jtree")
	StopAfter string   // stop after this pass (--stop-after)
	Disable   []string // passes skipped (--disable-pass); a later pass may not need what only they give
	Dump      []string // passes after which the corpus is dumped, or "all" (--dump-ir)
	DumpDir   string   // dumps go to DumpDir/NN-<pass>/
	Verify    bool     // run the invariant checker after every pass (--verify-ir)
}

// Step is one planned pipeline step.
type Step struct {
	Index    int // the pass's position in Options.Passes: the dump's NN
	Pass     *Pass
	Disabled bool
	Dump     bool
}

// DumpName is a dump directory's name: NN-<pass>.
func (s Step) DumpName() string { return fmt.Sprintf("%02d-%s", s.Index, s.Pass.Name) }

// Plan checks a pipeline against the passes' declarations and returns the steps up to StopAfter.
func (r *Registry) Plan(o Options) ([]Step, error) {
	index := map[string]int{}
	var steps []Step
	for i, name := range o.Passes {
		p := r.passes[name]
		if p == nil {
			return nil, fmt.Errorf("unknown pass %s", name)
		}
		if _, dup := index[name]; dup {
			return nil, fmt.Errorf("pass %s listed twice", name)
		}
		index[name] = i
		steps = append(steps, Step{Index: i, Pass: p})
	}
	in := func(set []string, what string) (map[string]bool, error) {
		out := map[string]bool{}
		for _, name := range set {
			if name == DumpAll && what == "dump" {
				for _, s := range steps {
					out[s.Pass.Name] = true
				}
				continue
			}
			if _, ok := index[name]; !ok {
				return nil, fmt.Errorf("%s: pass %s is not in the pipeline", what, name)
			}
			out[name] = true
		}
		return out, nil
	}
	disabled, err := in(o.Disable, "disable")
	if err != nil {
		return nil, err
	}
	dump, err := in(o.Dump, "dump")
	if err != nil {
		return nil, err
	}
	if o.StopAfter != "" {
		if _, ok := index[o.StopAfter]; !ok {
			return nil, fmt.Errorf("stop after: pass %s is not in the pipeline", o.StopAfter)
		}
		if disabled[o.StopAfter] {
			return nil, fmt.Errorf("stop after: pass %s is disabled", o.StopAfter)
		}
	}
	if len(dump) > 0 && o.DumpDir == "" {
		return nil, fmt.Errorf("dump: no output directory")
	}
	have := map[string]bool{}
	for _, a := range o.Initial {
		have[a] = true
	}
	for i := range steps {
		s := &steps[i]
		for _, a := range s.Pass.After {
			if j, ok := index[a]; ok && j > s.Index {
				return nil, fmt.Errorf("pass %s must run after %s", s.Pass.Name, a)
			}
		}
		s.Disabled, s.Dump = disabled[s.Pass.Name], dump[s.Pass.Name]
		if s.Disabled {
			continue
		}
		for _, need := range s.Pass.Needs {
			if !have[need] {
				return nil, fmt.Errorf("pass %s needs %s, which no earlier enabled pass gives", s.Pass.Name, need)
			}
		}
		for _, give := range s.Pass.Gives {
			have[give] = true
		}
	}
	if o.StopAfter != "" {
		steps = steps[:index[o.StopAfter]+1]
	}
	return steps, nil
}

// Run plans and runs a pipeline over s, verifying and dumping as asked. It returns the names of the passes run.
func (r *Registry) Run(s *State, o Options) ([]string, error) {
	steps, err := r.Plan(o)
	if err != nil {
		return nil, err
	}
	var ran []string
	for _, step := range steps {
		if step.Disabled {
			continue
		}
		p := step.Pass
		var snap *factSnapshot
		if s.Corpus != nil && !p.Keeps {
			snap = s.Corpus.snapshotFacts() // analysis facts ran before: lowering inherits them (facts.go)
		}
		if err := p.Run(s); err != nil {
			return ran, fmt.Errorf("pass %s: %w", p.Name, err)
		}
		if s.Corpus != nil && snap != nil {
			s.Corpus.inheritFacts(snap)
		}
		ran = append(ran, p.Name)
		if s.Corpus == nil {
			return ran, fmt.Errorf("pass %s: no corpus", p.Name)
		}
		h := &s.Corpus.Header
		h.Passes = append(h.Passes, PassStamp{Name: p.Name, Version: p.Version})
		if p.Stage != "" {
			h.Stage = p.Stage
		}
		if o.Verify {
			if problems := Verify(s.Corpus); len(problems) > 0 {
				return ran, fmt.Errorf("pass %s broke the IR invariants:\n%s", p.Name, problems)
			}
		}
		if step.Dump {
			dir := filepath.Join(o.DumpDir, step.DumpName())
			if err := os.RemoveAll(dir); err != nil {
				return ran, err
			}
			if err := WriteDir(s.Corpus, dir); err != nil {
				return ran, fmt.Errorf("dump after %s: %w", p.Name, err)
			}
		}
	}
	return ran, nil
}
