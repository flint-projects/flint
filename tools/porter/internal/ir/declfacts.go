// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strings"

	"flint/tools/porter/internal/body"
)

// DeclFacts are the declaration facts the body passes read (Decls), from the declaration passes' stage-L
// declarations: what B4 read from a golden case's decls.json or the porter's environment until B3.
type DeclFacts struct {
	d *declarer
}

// Facts are the declaration facts of a corpus the declaration passes ran on (nil before them).
func (s *State) Facts() *DeclFacts {
	if s.declState == nil {
		return nil
	}
	return &DeclFacts{d: s.declState}
}

// fieldDecl finds a field's declaration by symbol: the declared type, and the Field (or its pending Refused) node.
func (f *DeclFacts) fieldDecl(sym string) (*declType, *Node) {
	dt := f.d.byID[canonicalOf(symOwner(sym))]
	if dt == nil {
		return nil, nil
	}
	for _, m := range dt.node.Members {
		if (m.K == "Field" || m.K == "Refused") && m.Sym == sym {
			return dt, m
		}
	}
	return dt, nil
}

func (f *DeclFacts) Field(owner *Node, sym string) (*FieldFact, *Refusal) {
	name := symName(sym)
	if !own(owner, sym) {
		if dt, m := f.fieldDecl(sym); dt != nil && m != nil && contains(m.Mods, "static") || dt != nil && m != nil &&
			dt.javaIfc {
			return f.otherStatic(dt, m, name)
		}
		if w := f.world(sym); w != nil && w.Status == StatusMapped && w.D != "" && contains(w.Mods, "static") {
			if !contains(w.Mods, "final") {
				return nil, &Refusal{Form: "mutable static of another type", Detail: canonicalOf(symOwner(sym)) + "." +
					name, Slice: "facts"}
			}
			return &FieldFact{Callee: f.spellMember(canonicalOf(symOwner(sym)), w.D), Final: true, Static: true}, nil
		}
		return nil, &Refusal{Form: "inherited or outer field", Detail: name, Slice: "B5", Rule: "B30"}
	}
	dt, m := f.fieldDecl(sym)
	if dt == nil || m == nil {
		return nil, &Refusal{Form: "inherited or outer field", Detail: name, Slice: "B5", Rule: "B30"}
	}
	if m.K == "Refused" {
		return nil, &Refusal{Form: "pending field", Detail: name + ": " + m.Why, Slice: "facts"}
	}
	static := dt.javaIfc || contains(m.Mods, "static")
	fact := &FieldFact{Any: m.Type == sigObject}
	switch {
	case m.Storage == "skipped":
		return nil, &Refusal{Form: "serialVersionUID", Slice: "facts"}
	case m.Storage == StorageAtomic:
		// coordinator decision 4: B4's follow-up lowers its reads and writes to ProcessWord/ProcessSlot operations
		return nil, Defer("B4", "", "volatile field", "%s is %s (decision 4)", name, m.DType)
	case static:
		fact.DName, fact.Final, fact.Static = body.DName(name), true, true
	default:
		fact.DName, fact.Final = dt.names[name], contains(m.Mods, "final")
	}
	return fact, nil
}

// otherStatic is a static field of another type of the batch, spelled through that type.
func (f *DeclFacts) otherStatic(dt *declType, m *Node, name string) (*FieldFact, *Refusal) {
	if m.K == "Refused" {
		return nil, &Refusal{Form: "unmapped callee", Detail: m.Element, Slice: "facts"}
	}
	if !dt.javaIfc && !contains(m.Mods, "final") {
		return nil, &Refusal{Form: "mutable static of another type", Detail: dt.id + "." + name, Slice: "facts"}
	}
	if dt.info == nil || dt.info.D == "" {
		return nil, &Refusal{Form: "unmapped callee", Detail: m.Element, Slice: "facts"}
	}
	return &FieldFact{Callee: f.spellMember(dt.id, dt.info.D+"."+body.DName(name)), Final: true, Static: true}, nil
}

// spellMember spells another type's member through the type (Integer.MAX_VALUE), or by its own name.
func (f *DeclFacts) spellMember(typeID, symbol string) string {
	sp := &spelling{in: f.d.in}
	if info := f.d.in.Type(typeID); info != nil && info.D != "" && info.D == headOf(symbol) {
		spelled, _, _ := sp.nestedRef(typeID, info.D)
		return spelled + "." + lastOf(symbol)
	}
	return lastOf(symbol)
}

// world is a world symbol by its symbol.
func (f *DeclFacts) world(sym string) *Symbol {
	if f.d.world == nil {
		f.d.world = map[string]*Symbol{}
		for _, s := range f.d.st.Corpus.World.Symbols {
			f.d.world[s.Sym] = s
		}
	}
	return f.d.world[sym]
}

// TypeD spells a local's type as the body translator does: Object locals are refused (R23's Any waits for AnyOf).
func (f *DeclFacts) TypeD(owner *Node, sig string) (string, []string, *Refusal) {
	if sig == sigObject {
		return "", nil, &Refusal{Form: "Object local", Detail: "R23 Any", Slice: "facts"}
	}
	if strings.HasPrefix(sig, "T") || strings.Contains(sig, "<") {
		form := "generic type"
		if strings.HasPrefix(sig, "T") {
			form = "type variable"
		}
		return "", nil, &Refusal{Form: form, Detail: sig, Slice: "B7", Rule: "R27"}
	}
	dt := f.d.byID[typeID(owner)]
	sp := &spelling{in: f.d.in, params: map[string]bool{}, outer: map[string]bool{}, rules: map[string]bool{},
		imports: map[string]string{}}
	if dt != nil && dt.sp != nil {
		sp.pkg, sp.self, sp.selfD = dt.sp.pkg, dt.sp.self, dt.sp.selfD
	}
	if boxed, ok := boxedD(sig); ok {
		return boxed, []string{"Nullable=std.typecons.Nullable"}, nil
	}
	spelled, err := sp.typeD(sig, false, false, true)
	if err != nil {
		return "", nil, &Refusal{Form: "unmapped type", Detail: err.Error(), Slice: "facts"}
	}
	var imports []string
	for name, symbol := range sp.imports {
		imports = append(imports, name+"="+symbol)
	}
	return spelled, imports, nil
}

// boxedD is R5's D spelling of a boxed primitive (B35's locals hold Nullable).
func boxedD(sig string) (string, bool) {
	if p, ok := boxes[sig]; ok {
		return "Nullable!" + primD(p), true
	}
	return "", false
}

func (f *DeclFacts) ParamNames(_, m *Node) []string {
	names := make([]string, len(m.Params))
	for i, p := range m.Params {
		names[i] = p.DName
		if names[i] == "" {
			names[i] = body.DName(p.Name)
		}
	}
	return names
}

// ValueType reports whether a reference type's D counterpart is a struct or an enum (never null).
func (f *DeclFacts) ValueType(sig string) bool {
	t, err := parseSig(sig)
	if err != nil || t.kind != 'L' {
		return false
	}
	info := f.d.in.Type(canonicalOf(t.name))
	return info != nil && info.Value
}

func (f *DeclFacts) Virtual(owner, m *Node) bool { return javaVirtual(owner, m) }

func (f *DeclFacts) Throwable(owner *Node) bool {
	dt := f.d.byID[typeID(owner)]
	return dt != nil && dt.throwable
}
