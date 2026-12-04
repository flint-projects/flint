// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"reflect"
	"testing"
)

// TestVisitMatchesWalk: the reflection-free walk visits exactly the nodes Walk does, and eachChild names every
// node-valued field of Node.
func TestVisitMatchesWalk(t *testing.T) {
	fields := 0
	for _, f := range nodeFields {
		if f.nodes {
			fields++
		}
	}
	if fields != childFields {
		t.Fatalf("Node has %d node-valued fields, eachChild visits %d: add the new field to eachChild", fields,
			childFields)
	}
	for _, name := range []string{"sample", "forms", "calls", "statements"} {
		c := loadCase(t, name)
		for _, u := range c.Units {
			for _, d := range u.Decls {
				walked := map[*Node]bool{}
				Walk(d, "", func(_ string, n *Node) bool {
					walked[n] = true
					return true
				})
				visited := map[*Node]bool{}
				Visit(d, func(n *Node) bool {
					visited[n] = true
					return true
				})
				if !reflect.DeepEqual(walked, visited) {
					t.Errorf("%s: Walk visits %d nodes, Visit %d", u.Name, len(walked), len(visited))
				}
			}
		}
	}
}

// TestFactInheritance: a pass that builds a node in place of one carrying an analysis fact hands the fact on, and
// I12 then holds; a pass that changes the fact breaks I12. Facts of other keys are not inherited.
func TestFactInheritance(t *testing.T) {
	c := loadCase(t, "calls")
	var ret *Node
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Visit(d, func(n *Node) bool {
				if ret == nil && n.K == "Return" && n.X != nil {
					ret = n
				}
				return true
			})
		}
	}
	if ret == nil {
		t.Fatal("no return in the case")
	}
	ret.X.Facts = map[string]string{"pta": "exact:T:b5.Base nonnull", "nulls": "B27"}
	c.SealAnalysisFacts()
	origin := ret.X
	snap := c.snapshotFacts()
	ret.X = &Node{K: "Local", Local: "L1", T: origin.T, P: origin.P}
	c.inheritFacts(snap)
	if got := ret.X.Facts["pta"]; got != "exact:T:b5.Base nonnull" {
		t.Fatalf("inherited %q", got)
	}
	if _, ok := ret.X.Facts["nulls"]; ok {
		t.Fatalf("a lowering pass's own fact was inherited")
	}
	if ps := c.factProblems(ret.X); len(ps) > 0 {
		t.Fatalf("I12: %v", ps)
	}
	ret.X.Facts["pta"] = "open"
	if ps := c.factProblems(ret.X); len(ps) != 1 {
		t.Fatalf("a changed fact must break I12, got %v", ps)
	}
	stray := &Node{K: "Lit", T: "I", Facts: map[string]string{"pta": "open"}}
	if ps := c.factProblems(stray); len(ps) != 1 {
		t.Fatalf("a fact without a J origin must break I12, got %v", ps)
	}
}
