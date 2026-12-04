// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"flint/tools/porter/internal/ir"
)

// Options select one build-time initialization run.
type Options struct {
	Temurin bool   // run tier 2 (and the perturbation run); without it simulator values are unchecked
	Java    string // the pinned Temurin's directory
	Scratch string // where the generated driver and its runs go
	// ClassPath holds the corpus's compiled classes when they aren't the JDK's own (a golden case's)
	ClassPath string
	Log       func(string)
}

// Result is a run's plan and evaluated snapshot.
type Result struct {
	Index      *Index
	Classifier *Classifier
	Plan       *Plan
	Snapshot   *Snapshot
	Simulated  map[string]*ClassSnap // T: -> the simulator's snapshot of a build class (tier 1)
	SimAborts  map[string]string     // T: -> why the simulator gave up
}

// Run classifies, evaluates and decides every field's form.
func Run(c *ir.Corpus, p *Policy, o Options) (*Result, error) {
	x := NewIndex(c)
	plan, cl := Classify(x, p)
	r := &Result{Index: x, Classifier: cl, Plan: plan}
	if err := r.evaluate(o); err != nil {
		return nil, err
	}
	return r, nil
}
