// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"flint/tools/porter/internal/ir"
)

// How a static field is used at one site.
const (
	UseRead      = "read"      // its value flows on (a local, an argument, a return, a comparison)
	UseElem      = "elem"      // an element of its array is read
	UseLen       = "len"       // its array's length is read
	UseWrite     = "write"     // the field is assigned
	UseElemWrite = "elemwrite" // an element of its array is assigned
	UseCall      = "call"      // a method is called on its object
	UseDeref     = "deref"     // a field of its object is read
)

// Use is one site that names a static field.
type Use struct {
	Kind   string
	Clinit bool   // inside its owner's static initializer (field initializers and static blocks)
	Where  string // the enclosing member's symbol (or the owner type's for an initializer)
}

// Uses are every static field's uses over the corpus, by F: symbol.
type Uses map[string][]Use

// ScanUses walks every body of the corpus once.
func ScanUses(x *Index) Uses {
	u := Uses{}
	for _, s := range x.Sorted() {
		t := x.Types[s]
		for _, m := range t.Node.Members {
			switch m.K {
			case "Field":
				if m.Init != nil {
					clinit := hasMod(m, "static") || t.Interface()
					u.scan(m.Init, nil, nil, t.Sym, clinit, m.Sym)
				}
			case "Init":
				u.scan(m.Body, nil, nil, t.Sym, m.Static, t.Sym)
			case "Method":
				if m.Body != nil {
					u.scan(m.Body, nil, nil, t.Sym, false, m.Sym)
				}
			case "EnumConstant":
				for _, a := range m.Args {
					u.scan(a, nil, nil, t.Sym, true, t.Sym)
				}
			}
		}
	}
	return u
}

// scan records the static uses under n; owner is the type whose initializer n is part of when clinit is set.
func (u Uses) scan(n, parent, grand *ir.Node, owner string, clinit bool, where string) {
	if n == nil {
		return
	}
	switch n.K {
	case "Type":
		return // a nested type's members are scanned as its own (ScanUses visits every indexed type)
	case "Lambda":
		clinit = false // a lambda's body runs when it is called, not during initialization
	case "GetStatic":
		f, _, _ := SplitField(n.Sym)
		u[n.Sym] = append(u[n.Sym], Use{Kind: useKind(n, parent, grand), Clinit: clinit && f == owner, Where: where})
	}
	for _, c := range n.Children() {
		if c.Node.K == "Type" {
			continue
		}
		u.scan(c.Node, n, parent, owner, clinit, where)
	}
}

// useKind classifies a GetStatic by its parent (and, for an array element, the element's parent).
func useKind(n, parent, grand *ir.Node) string {
	if parent == nil {
		return UseRead
	}
	switch parent.K {
	case "Assign", "CompoundAssign":
		if parent.Lhs == n {
			return UseWrite
		}
	case "IncDec":
		return UseWrite
	case "ArrayLen":
		return UseLen
	case "ArrayGet":
		if parent.X == n {
			if grand != nil && ((grand.K == "Assign" || grand.K == "CompoundAssign") && grand.Lhs == parent ||
				grand.K == "IncDec") {
				return UseElemWrite
			}
			return UseElem
		}
	case "Call":
		if parent.Recv == n {
			return UseCall
		}
	case "GetField":
		if parent.Recv == n {
			return UseDeref
		}
	}
	return UseRead
}

// ReadOnlyOutsideInit reports whether every use of a static outside its owner's initializer only reads it: elements
// and length for an array, the value otherwise; no write, no element write, no call on it, no escape of an array.
func (u Uses) ReadOnlyOutsideInit(field string, array bool) bool {
	for _, use := range u[field] {
		if use.Clinit {
			continue
		}
		switch use.Kind {
		case UseElem, UseLen:
		case UseRead:
			if array {
				return false
			}
		default:
			return false
		}
	}
	return true
}

// WrittenOutsideInit reports whether a static is assigned anywhere but its owner's initializer (S10).
func (u Uses) WrittenOutsideInit(field string) bool {
	for _, use := range u[field] {
		if !use.Clinit && use.Kind == UseWrite {
			return true
		}
	}
	return false
}
