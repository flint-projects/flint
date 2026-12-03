// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

// AttrsName is the attrs pass's name.
const AttrsName = "attrs"

// AttrsPass is L15 (compiler-ir.md 2.1, jdk-port.md rule 6): the attributes a lowered body's forms allow. A body is
// pure unless it reads or writes mutable static state, nothrow unless it may throw (B20's helpers, B35's unboxing),
// and @nogc unless it allocates (B19's ~, B35's NullPointerException). A virtual member gets none: they would bind
// every override. B4's forms call nothing, so no fixpoint over callees is needed yet; B5's calls add one.
var AttrsPass = &Pass{Name: AttrsName, Version: 1, Stage: StageL, Needs: []string{"fir", "lowered"},
	Gives: []string{"attrs"}, After: []string{PendingName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) {
			m := cd.member
			if m.K != "Method" || m.Body == nil || m.Body.K != "Block" {
				return
			}
			m.Attrs = BodyAttrs(cd.owner, m, decls)
		})
		return nil
	}}

// BodyAttrs are the D attributes a lowered body allows: "pure", "nothrow" and "@nogc", in that order.
func BodyAttrs(owner, m *Node, decls Decls) []string {
	if decls.Virtual(owner, m) {
		return nil
	}
	pure, nothrow, nogc := true, true, true
	Walk(m.Body, "", func(_ string, n *Node) bool {
		switch n.K {
		case "DCall":
			switch n.Callee {
			case "idiv", "irem", "ldiv", "lrem", "throwNullPointerException":
				nothrow, nogc = false, false
			}
		case "Cat":
			nogc = false
		case "CompoundAssign":
			if n.Op == "~" {
				nogc = false
			}
		case "GetField", "GetStatic":
			if f, r := decls.Field(owner, n.Sym); r == nil && f.Static && !f.Final {
				pure = false
			}
		case "Assign":
			if l := n.Lhs; l.K == "GetStatic" || l.K == "GetField" {
				if f, r := decls.Field(owner, l.Sym); r == nil && f.Static {
					pure = false
				}
			}
		case "Type":
			return false
		}
		return true
	})
	var out []string
	if pure {
		out = append(out, "pure")
	}
	if nothrow {
		out = append(out, "nothrow")
	}
	if nogc {
		out = append(out, "@nogc")
	}
	return out
}
