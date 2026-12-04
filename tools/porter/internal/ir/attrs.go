// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "strings"

// AttrsName is the attrs pass's name.
const AttrsName = "attrs"

// AttrsPass is L15 (compiler-ir.md 2.1, jdk-port.md rule 6): the attributes a lowered body's forms allow. A body is
// pure unless it reads or writes mutable static state, nothrow unless it may throw (B20's helpers, B35's unboxing,
// a throw, a NullCheck), and @nogc unless it allocates (B19's ~, B35's NullPointerException, new, dup). A call has
// at most its callee's attributes, as the facts give them (B5): until B8's settle iterates the batch, a member of
// the class carries what its declaration facts say. A virtual member gets none: they would bind every override.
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
	return VirtualBodyAttrs(owner, m, decls)
}

// VirtualBodyAttrs is BodyAttrs for a virtual function's body: the attributes the body itself allows, which the
// whole-library compile checks against a root's declared ones (CL81).
func VirtualBodyAttrs(owner, m *Node, decls Decls) []string {
	pure, nothrow, nogc := true, true, true
	meet := func(f *CalleeFact) {
		pure = pure && contains(f.Attrs, "pure")
		nothrow = nothrow && contains(f.Attrs, "nothrow")
		nogc = nogc && contains(f.Attrs, "@nogc")
	}
	callee := func(n *Node) {
		// B5: a caller has at most its callee's attributes; one the facts don't know gives none
		if f, r := decls.Callee(owner, n.Sym, ""); r == nil {
			meet(f)
		} else {
			pure, nothrow, nogc = false, false, false
		}
	}
	Walk(m.Body, "", func(_ string, n *Node) bool {
		if contains(n.Rules, "B27") {
			pure, nothrow = false, false // a monitor is state, and entering it may throw
		}
		if contains(n.Rules, "B46") {
			pure = false // an atomic load or store is shared state, whichever object holds the field (B48's outer)
		}
		switch n.K {
		case "DCall":
			switch n.Callee {
			case "idiv", "irem", "ldiv", "lrem", "throwNullPointerException", "javaCharAt", "javaStore":
				nothrow, nogc = false, false
			case "setSuppression_": // CL81's JavaThrowable: the no-trace marker (C10) and the suppressed list allocate
				nogc = false
			case "fillInStackTrace": // CL61's virtual call (a subclass overrides it): no attributes known
				pure, nothrow, nogc = false, false, false
			case "javaString", LibraryFloatingString:
				nogc = false // the tree's string conversion allocates its result
			}
			if strings.HasPrefix(n.Callee, LibraryCast+"!") {
				nothrow, nogc = false, false // a downcast throws ClassCastException
			}
			if n.Sym != "" {
				callee(n)
			}
		case "Access":
			callee(n)
		case "New":
			nogc = false
			callee(n)
		case "DNew":
			nogc = false // B18's NullPointerException, whose constructor is pure
		case "CtorCall":
			if f, r := decls.Delegation(owner, n.Sym, n.Kind == "this", len(n.Args)); r == nil {
				meet(f)
			} else if !n.Implicit {
				pure, nothrow, nogc = false, false, false
			}
		case "Throw", "NullCheck":
			nothrow, nogc = false, false
		case "CheckedIndex":
			nothrow, nogc = false, false // B31: ArrayIndexOutOfBoundsException
		case "NewArray":
			nogc = false
			if len(n.Dims) > 0 {
				nothrow = false // B31: NegativeArraySizeException
			}
		case "Dup":
			nogc = false
		case "Cat":
			nogc = false
		case "CompoundAssign":
			if n.Op == "~" {
				nogc = false
			}
		case "GetField", "GetStatic":
			if f, r := decls.Field(owner, n.Sym); r == nil && (f.Static && !f.Final || f.Atomic != "") {
				pure = false // B46: an atomic load or store is shared state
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
