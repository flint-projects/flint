// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

// PendingName is the pending pass's name.
const PendingName = "pending"

// PendingPass ends the body lowering (B4): I7's policy. A member whose code still holds a refusal (or a form no
// pass lowered) becomes a pending member, a Refused node in its type's members with its element and the first
// refusal in source order; the corpus is then in stage L. When B5 and B6 add passes, pending stays the last of the
// lowering passes.
var PendingPass = &Pass{Name: PendingName, Version: 1, Stage: StageL, Needs: []string{"fir", "control"},
	Gives: []string{"lowered"}, After: []string{ControlName, NullsName, OrderName}, Run: func(s *State) error {
		var typeDecl func(t *Node)
		typeDecl = func(t *Node) {
			for i, m := range t.Members {
				switch m.K {
				case "Type":
					typeDecl(m)
				case "Method", "Init", "Field", "EnumConstant":
					if first := FirstRefusal(m); first != nil {
						t.Members[i] = pendingMember(t, m, first)
					}
				}
			}
		}
		for _, u := range s.Corpus.Units {
			for _, d := range u.Decls {
				if d.K == "Type" {
					typeDecl(d)
				}
			}
		}
		return nil
	}}

// FirstRefusal is the member's first refusal in source order (I7), or a Refused standing for the first form no
// pass lowered; nil when its code is lowered.
func FirstRefusal(m *Node) *Node {
	var first *Node
	at := -1
	for _, root := range codeRoots(m) {
		var visit func(n *Node, pos int)
		visit = func(n *Node, pos int) {
			if n == nil {
				return
			}
			if len(n.P) == 2 {
				pos = n.P[0]
			}
			var found *Node
			switch {
			case n.K == "Refused":
				found = n
			case !Spec(n.K).InStage(StageL) || stageOnlyJ(n):
				found = &Node{K: "Refused", Form: "unlowered " + n.K, Why: "B4: no pass lowered it", P: n.P,
					Implicit: len(n.P) != 2}
			}
			if found != nil {
				if first == nil || pos < at {
					first, at = found, pos
				}
				return
			}
			for _, c := range n.Children() {
				visit(c.Node, pos)
			}
		}
		pos := -1
		if len(m.P) == 2 {
			pos = m.P[0]
		}
		visit(*root, pos)
	}
	return first
}

// stageOnlyJ reports the J-only forms of kinds stage L keeps (I4).
func stageOnlyJ(n *Node) bool {
	switch {
	case n.K == "Conv" && (n.Kind == "box" || n.Kind == "unbox" || n.Kind == "string"):
		return true
	case n.K == "Try" && len(n.Resources) > 0:
		return true
	case (n.K == "Switch" || n.K == "SwitchExpr") && (n.Kind == "string" || n.Kind == "enum" || n.Kind == "pattern"):
		// B6's control lowers a statement switch on a String (B40) or a D enum (B42) to D's own
		return !(n.K == "Switch" && (contains(n.Rules, "B40") || contains(n.Rules, "B42")))
	case n.K == "CompoundAssign":
		for _, c := range n.Conv {
			if len(c) > 7 && c[:7] == "narrow:" {
				return true
			}
		}
	}
	return false
}

// pendingMember is the Refused member that replaces a member whose code didn't lower.
func pendingMember(t, m, first *Node) *Node {
	element := m.Element
	if element == "" {
		switch {
		case m.K == "Init" && m.Static:
			element = t.Element + "#<clinit>"
		case m.K == "Init":
			element = t.Element + "#<init>{}"
		default:
			element = t.Element + "#" + m.Name
		}
	}
	// the member stays declared (its symbol is still referenced, and B3 prints it pending)
	return &Node{K: "Refused", Form: first.Form, Why: first.Why, Rule: first.Rule, Element: element, Sym: m.Sym,
		Mods: PendingMods(m), By: PendingName, Line: m.Line, P: m.P, Implicit: m.Implicit}
}
