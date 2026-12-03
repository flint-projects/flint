// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"os"
	"strings"

	"flint/tools/porter/internal/body"
)

// NoDecls are the facts of a corpus without declaration facts: every D spelling is refused, as B3's (the body
// passes still run, so their refusals can be measured).
type NoDecls struct{}

func (NoDecls) Field(_ *Node, sym string) (*FieldFact, *Refusal) {
	return nil, Defer("B3", "", "declaration facts", "the D storage of %s", sym)
}
func (NoDecls) TypeD(_, _ *Node, sig string) (string, []string, *Refusal) {
	if d, ok := plainTypeD(sig); ok {
		return d, nil, nil
	}
	return "", nil, Defer("B3", "", "declaration facts", "the D spelling of %s", sig)
}
func (NoDecls) ParamNames(_, _ *Node) []string   { return nil }
func (NoDecls) ValueType(string) bool            { return false }
func (NoDecls) Virtual(owner, method *Node) bool { return javaVirtual(owner, method) }
func (NoDecls) Throwable(*Node) bool             { return false }
func (NoDecls) Callee(_ *Node, sym, _ string) (*CalleeFact, *Refusal) {
	return nil, Defer("B3", "", "declaration facts", "the D target of %s", sym)
}
func (NoDecls) Delegation(_ *Node, sym string, _ bool, _ int) (*CalleeFact, *Refusal) {
	return nil, Defer("B3", "", "declaration facts", "the D target of %s", sym)
}
func (NoDecls) Inherited(_ *Node, sym string) (*FieldFact, *Refusal) {
	return nil, Defer("B3", "", "declaration facts", "the D storage of %s", sym)
}
func plainTypeD(sig string) (string, bool) {
	switch {
	case isPrim(sig):
		return primD(sig), true
	case sig == sigString:
		return "string", true
	case isArray(sig):
		if inner, ok := plainTypeD(sig[1:]); ok {
			return inner + "[]", true
		}
	}
	return "", false
}

// javaVirtual is the dispatch rule of the porter's virtualIn from Java's modifiers alone: D dispatches a public or
// protected method that isn't static or final, of a class that isn't final (an interface's methods are public).
func javaVirtual(owner, m *Node) bool {
	if m.Role == "ctor" || contains(m.Mods, "static") || contains(m.Mods, "final") || contains(m.Mods, "private") ||
		contains(owner.Mods, "final") {
		return false
	}
	return owner.JavaKind == "interface" || contains(m.Mods, "public") || contains(m.Mods, "protected")
}

// DeclsFileSchema is a golden case's decls.json schema: the declaration facts B3 will give.
const DeclsFileSchema = "flint.fir-decls/1"

// DeclsFile is decls.json: the facts of the fields a case's bodies read (by symbol), the D spellings of the types
// its locals declare (by signature), parameter names that differ from R19's (by method symbol), D value types,
// Throwable types and virtual-dispatch overrides.
type DeclsFile struct {
	Schema     string                `json:"schema"`
	Fields     map[string]*FieldFact `json:"fields,omitempty"`
	Types      map[string]TypeFact   `json:"types,omitempty"`
	Params     map[string][]string   `json:"params,omitempty"`
	ValueTypes []string              `json:"valueTypes,omitempty"`
	Throwables []string              `json:"throwables,omitempty"` // type symbols
	// Callees are the D targets of the methods and constructors the bodies call, by symbol (B5).
	Callees map[string]*CalleeFact `json:"callees,omitempty"`
	// Inherited are the supertype fields the bodies name without their type, by symbol (B30).
	Inherited map[string]*FieldFact `json:"inherited,omitempty"`
	// Refused: a field, method or constructor symbol or a type signature -> "[slice ]form: detail".
	Refused map[string]string `json:"refused,omitempty"`
}

// TypeFact is a type's D spelling and its imports.
type TypeFact struct {
	D       string   `json:"d"`
	Imports []string `json:"imports,omitempty"`
}

// fileDecls serves a DeclsFile.
type fileDecls struct{ f *DeclsFile }

// ReadDecls reads a decls.json.
func ReadDecls(path string) (Decls, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var f DeclsFile
	if err := Unmarshal(data, &f); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	if f.Schema != DeclsFileSchema {
		return nil, fmt.Errorf("%s: schema %q, want %q", path, f.Schema, DeclsFileSchema)
	}
	return fileDecls{&f}, nil
}

// refusal reads a Refused entry: "[<slice> ]<form>: <detail>", the slice B3, B5, B6 or B7 when a later slice decides
// the fact.
func refusal(why string) *Refusal {
	slice := "B4"
	if s, rest, ok := strings.Cut(why, " "); ok && len(s) >= 2 && s[0] == 'B' && s[1] >= '0' && s[1] <= '9' {
		slice, why = s, rest
	}
	form, detail, _ := strings.Cut(why, ": ")
	return &Refusal{Form: form, Detail: detail, Slice: slice}
}

func (d fileDecls) Field(_ *Node, sym string) (*FieldFact, *Refusal) {
	if why, ok := d.f.Refused[sym]; ok {
		return nil, refusal(why)
	}
	f, ok := d.f.Fields[sym]
	if !ok {
		return nil, Defer("B3", "", "declaration facts", "the D storage of %s", sym)
	}
	return f, nil
}

func (d fileDecls) TypeD(_, _ *Node, sig string) (string, []string, *Refusal) {
	if why, ok := d.f.Refused[sig]; ok {
		return "", nil, refusal(why)
	}
	if t, ok := d.f.Types[sig]; ok {
		return t.D, t.Imports, nil
	}
	return NoDecls{}.TypeD(nil, nil, sig)
}

func (d fileDecls) ParamNames(_, m *Node) []string {
	if names, ok := d.f.Params[m.Sym]; ok {
		return names
	}
	names := make([]string, len(m.Params))
	for i, p := range m.Params {
		names[i] = body.DName(p.Name)
	}
	return names
}

func (d fileDecls) ValueType(sig string) bool        { return contains(d.f.ValueTypes, sig) }
func (d fileDecls) Virtual(owner, method *Node) bool { return javaVirtual(owner, method) }
func (d fileDecls) Throwable(owner *Node) bool       { return contains(d.f.Throwables, owner.Sym) }

func (d fileDecls) Callee(_ *Node, sym, _ string) (*CalleeFact, *Refusal) {
	if why, ok := d.f.Refused[sym]; ok {
		return nil, refusal(why)
	}
	if c, ok := d.f.Callees[sym]; ok {
		return c, nil
	}
	return NoDecls{}.Callee(nil, sym, "")
}

func (d fileDecls) Delegation(_ *Node, sym string, _ bool, _ int) (*CalleeFact, *Refusal) {
	return d.Callee(nil, sym, "")
}

func (d fileDecls) Inherited(_ *Node, sym string) (*FieldFact, *Refusal) {
	if why, ok := d.f.Refused[sym]; ok {
		return nil, refusal(why)
	}
	if f, ok := d.f.Inherited[sym]; ok {
		return f, nil
	}
	return NoDecls{}.Inherited(nil, sym)
}
