// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"fmt"
	"sort"

	"flint/tools/porter/internal/ir"
)

// settle, the batch fixpoint on FIR (ADR-037 Phase B, B8; compiler-ir.md 2.1, L16). A batch type's lowering depends
// on the D facts of its bases and interfaces, and those may be types the same batch generates. Porter.Emit settles
// that by rendering the batch, writing it to an overlay and describing the overlay again with a D compiler, pass after
// pass, until the output stops changing. Settle reads the generated types' facts off their stage-L declarations
// (IRFacts) instead, so a round is a lowering of the batch in memory: only hand-written D is described, once.

// Lowerer lowers one batch type to stage L, given the D facts of its bases and interfaces. An *Unsupported error
// rejects the type for this round (Derive's contract). Until B3–B7's passes exist, a test or the bridge supplies it.
type Lowerer func(typeID string, facts Facts) (*ir.Unit, error)

// FactsSource gives a type's Facts in a round: from the IR of the types the previous round generated, and from
// descriptions of hand-written D for the rest.
type FactsSource func(typeID string, generated *IRFacts) Facts

// SettleResult is what Settle settled on.
type SettleResult struct {
	Units    map[string]*ir.Unit // the generated types' stage-L units, by type id
	Rejected map[string]string   // the types the batch could not generate, with the reason
	Rounds   int
}

// Settle runs lowering rounds over the batch (in order) until a round generates the same types with the same IR as
// the one before, or maxRounds have run. onBatch, when set, learns each round's generated set before the next round
// (the porter predicts batch rows from it: Universe.Batch). As in Porter.Emit, two types that each need the other's
// facts can trade places forever: once a generated set repeats, the batch restarts from the union of the repeating
// sets and from then on only shrinks, so it settles in finitely many rounds.
func Settle(order []string, lower Lowerer, facts FactsSource, onBatch func(map[string]bool), maxRounds int) (*SettleResult,
	error) {
	var prev map[string][]byte
	var prevUnits map[string]*ir.Unit
	var seen []map[string]bool
	var batch map[string]bool
	shrinking := false
	result := &SettleResult{}
	for round := 0; round < maxRounds; round++ {
		var generated *IRFacts
		if prevUnits != nil {
			list := make([]*ir.Unit, 0, len(prevUnits))
			for _, t := range order {
				if u, ok := prevUnits[t]; ok {
					list = append(list, u)
				}
			}
			generated = NewIRFacts(list)
		} else {
			generated = NewIRFacts(nil)
		}
		units, rejected, digests := map[string]*ir.Unit{}, map[string]string{}, map[string][]byte{}
		for _, t := range order {
			u, err := lower(t, facts(t, generated))
			if err != nil {
				if AsUnsupported(err) == nil {
					return nil, err
				}
				rejected[t] = err.Error()
				continue
			}
			data, err := ir.Marshal(u)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", t, err)
			}
			units[t], digests[t] = u, data
		}
		result.Units, result.Rejected, result.Rounds = units, rejected, round+1
		current := map[string]bool{}
		for t := range units {
			current[t] = true
		}
		next := map[string]bool{}
		switch at := indexOfSet(seen, current); {
		case shrinking:
			for t := range batch {
				if current[t] {
					next[t] = true
				}
			}
		case at >= 0:
			for _, state := range seen[at:] {
				for t := range state {
					next[t] = true
				}
			}
			shrinking = true
		default:
			next = current
		}
		seen = append(seen, current)
		changed := batch == nil || !sameSet(batch, next)
		batch = next
		if onBatch != nil {
			onBatch(batch)
		}
		if !changed && sameDigests(prev, digests) {
			break
		}
		prev, prevUnits = digests, units
	}
	return result, nil
}

func sameDigests(a, b map[string][]byte) bool {
	if a == nil || len(a) != len(b) {
		return false
	}
	for k, v := range a {
		if w, ok := b[k]; !ok || !bytes.Equal(v, w) {
			return false
		}
	}
	return true
}

// SettledTypes are a settle result's generated type ids, sorted.
func (r *SettleResult) SettledTypes() []string {
	out := make([]string, 0, len(r.Units))
	for t := range r.Units {
		out = append(out, t)
	}
	sort.Strings(out)
	return out
}
