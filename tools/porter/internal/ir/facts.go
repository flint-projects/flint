// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"sort"
	"strings"
)

// Analysis facts across lowering (G0 of the analysis design, coordination graalvm-design.md section 3; invariant
// I12). The analysis passes (tools/porter/internal/analysis) run on stage J and write their results into Node.Facts
// under their own pass name. Lowering then builds stage-L nodes from stage-J ones; a node a lowering pass puts in
// the place of a stage-J node holds the same Java value, so it inherits that node's analysis facts. The rule is
// applied once, by the pass manager, for every pass after the analysis: no lowering pass needs to know the facts.
//
//	inheritance: when a pass replaces a child that carries analysis facts with a node it created, the new node takes
//	             the facts it lacks, and its J origin is the old child's origin. A list child is matched by index
//	             when the list kept its length, and a Type's member by symbol. A deep copy (copyNode: B39's
//	             multi-catch clauses, a receiver read twice) keeps its original's facts and has it as its origin;
//	I12:         a fact on any node equals the fact of its J origin as the analysis wrote it.
//
// The ledger lives with the corpus in memory only: a corpus read back from a dump carries its facts but no origins,
// and I12 is then not checked.

// analysisFactKeys are the Node.Facts keys the analysis passes write (their pass names), in a fixed order.
var analysisFactKeys = [...]string{"hierarchy", "pta"}

// AnalysisFact reports whether a Node.Facts key is an analysis pass's.
func AnalysisFact(key string) bool { return factIndex(key) >= 0 }

func factIndex(key string) int {
	for i, k := range analysisFactKeys {
		if k == key {
			return i
		}
	}
	return -1
}

// ledgerFacts are one J node's analysis facts, by key index.
type ledgerFacts struct {
	value [len(analysisFactKeys)]string
	has   [len(analysisFactKeys)]bool
}

// factLedger records the analysis facts as written on stage-J nodes; each later node finds its J origin through
// Node.origin (set by copyNode, and by the inheritance below for a node built in place of another).
type factLedger struct {
	facts map[*Node]*ledgerFacts
}

func (l *factLedger) originOf(n *Node) *Node {
	for x, depth := n, 0; x != nil && depth < 64; x, depth = x.origin, depth+1 {
		if _, ok := l.facts[x]; ok {
			return x
		}
	}
	return n
}

// SealAnalysisFacts records every analysis fact now on the corpus as written by the analysis: an analysis pass
// calls it when it has written its facts. Later passes' nodes are checked against these (I12).
func (c *Corpus) SealAnalysisFacts() {
	if c.ledger == nil {
		c.ledger = &factLedger{facts: map[*Node]*ledgerFacts{}}
	}
	l := c.ledger
	eachNode(c, func(n *Node) {
		for k, v := range n.Facts {
			i := factIndex(k)
			if i < 0 {
				continue
			}
			o := l.originOf(n)
			lf := l.facts[o]
			if lf == nil {
				lf = &ledgerFacts{}
				l.facts[o] = lf
			}
			lf.value[i], lf.has[i] = v, true
		}
	})
}

// HasAnalysisFacts reports whether an analysis pass sealed facts on the corpus.
func (c *Corpus) HasAnalysisFacts() bool { return c.ledger != nil }

func eachNode(c *Corpus, visit func(*Node)) {
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Visit(d, func(n *Node) bool {
				visit(n)
				return true
			})
		}
	}
}

// factSlot is one child carrying analysis facts, where it sits before a pass runs.
type factSlot struct {
	parent *Node
	field  string
	index  int
	length int // the list's length (list fields)
	child  *Node
}

// factSnapshot is what the pass manager records before a pass, to apply inheritance after it.
type factSnapshot struct {
	slots []factSlot
	old   map[*Node]bool
}

// snapshotFacts records the children carrying analysis facts and every node before a pass (nil without analysis).
func (c *Corpus) snapshotFacts() *factSnapshot {
	if c.ledger == nil {
		return nil
	}
	s := &factSnapshot{old: map[*Node]bool{}}
	eachNode(c, func(n *Node) {
		s.old[n] = true
		carries := false
		n.eachChild(func(ch *Node) { carries = carries || hasAnalysisFact(ch) })
		if !carries {
			return
		}
		for _, ch := range n.Children() {
			if !hasAnalysisFact(ch.Node) {
				continue
			}
			length := 0
			if ch.Index >= 0 {
				length = listLen(n, ch.Field)
			}
			s.slots = append(s.slots, factSlot{parent: n, field: ch.Field, index: ch.Index, length: length, child: ch.Node})
		}
	})
	return s
}

func hasAnalysisFact(n *Node) bool {
	for k := range n.Facts {
		if factIndex(k) >= 0 {
			return true
		}
	}
	return false
}

// listLen is the length of a list field of n.
func listLen(n *Node, field string) int {
	count := 0
	for _, ch := range n.Children() {
		if ch.Field == field {
			count++
		}
	}
	return count
}

// childAt is the child of n at a field and index now, or nil.
func childAt(n *Node, field string, index int) (*Node, int) {
	var at *Node
	length := 0
	for _, ch := range n.Children() {
		if ch.Field != field {
			continue
		}
		if ch.Index == index {
			at = ch.Node
		}
		length++
	}
	return at, length
}

// inheritFacts applies the inheritance rule after a pass.
func (c *Corpus) inheritFacts(s *factSnapshot) {
	if s == nil {
		return
	}
	l := c.ledger
	for _, slot := range s.slots {
		cur, length := childAt(slot.parent, slot.field, slot.index)
		if slot.index >= 0 && length != slot.length {
			cur = nil
			if slot.field == "members" && slot.child.Sym != "" {
				for _, ch := range slot.parent.Children() {
					if ch.Field == "members" && ch.Node.Sym == slot.child.Sym && !s.old[ch.Node] {
						cur = ch.Node
					}
				}
			}
		}
		if cur == nil || cur == slot.child || s.old[cur] {
			continue
		}
		for k, v := range slot.child.Facts {
			if factIndex(k) < 0 {
				continue
			}
			if cur.Facts == nil {
				cur.Facts = map[string]string{}
			}
			if _, ok := cur.Facts[k]; !ok {
				cur.Facts[k] = v
			}
		}
		cur.origin = l.originOf(slot.child)
	}
}

// factProblems checks I12 on one node: each analysis fact equals its J origin's.
func (c *Corpus) factProblems(n *Node) []string {
	if c.ledger == nil || len(n.Facts) == 0 {
		return nil
	}
	var keys []string
	for k := range n.Facts {
		if factIndex(k) >= 0 {
			keys = append(keys, k)
		}
	}
	if len(keys) == 0 {
		return nil
	}
	sort.Strings(keys)
	var out []string
	o := c.ledger.originOf(n)
	lf := c.ledger.facts[o]
	for _, k := range keys {
		i := factIndex(k)
		ok := lf != nil && lf.has[i]
		want := ""
		if ok {
			want = lf.value[i]
		}
		switch {
		case !ok:
			out = append(out, fmt.Sprintf("fact %s=%q has no stage-J origin that the analysis wrote it on", k,
				clip(n.Facts[k])))
		case want != n.Facts[k]:
			out = append(out, fmt.Sprintf("fact %s=%q differs from its J origin's %q", k, clip(n.Facts[k]), clip(want)))
		}
	}
	return out
}

func clip(s string) string {
	if len(s) > 80 {
		return s[:77] + "..."
	}
	return strings.TrimSpace(s)
}
