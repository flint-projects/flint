// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package jtree reads flint.jtree/1, the typed Java trees the javac plugin (tools/porter/javac-plugin) writes per
// compilation unit: every symbol resolved, every call's chosen method, conversions, inferred type arguments,
// lambda targets, captures and constants (docs/spring/phase2/jtree-schema.md).
package jtree

import (
	"encoding/json"
	"fmt"
	"os"
	"regexp"
	"strings"
)

// Schema is the schema id a unit file must carry.
const Schema = "flint.jtree/1"

// MethodRef is a method or constructor symbol: the declaring type, the name and the erased declaration.
type MethodRef struct {
	Owner     string   `json:"owner"`
	Name      string   `json:"name"`
	Desc      string   `json:"desc"`
	Params    []string `json:"params"`
	Static    bool     `json:"static"`
	Varargs   bool     `json:"varargs"`
	Interface bool     `json:"interface"`
}

// Sym is the symbol a name resolves to.
type Sym struct {
	Kind   string     `json:"kind"` // field, enum_constant, local_variable, parameter, class, method, ...
	Owner  string     `json:"owner"`
	Name   string     `json:"name"`
	T      string     `json:"t"`
	Desc   string     `json:"desc"` // a field's JVM descriptor (its erasure's)
	Static bool       `json:"static"`
	Final  bool       `json:"final"`
	Decl   *int       `json:"decl"`
	Ref    *MethodRef `json:"ref"`
}

// Local reports whether the symbol is a local variable, parameter or other method-local variable.
func (s *Sym) Local() bool {
	if s == nil {
		return false
	}
	switch s.Kind {
	case "local_variable", "parameter", "exception_parameter", "resource_variable", "binding_variable":
		return true
	}
	return false
}

// Field reports whether the symbol is a field or enum constant.
func (s *Sym) Field() bool { return s != nil && (s.Kind == "field" || s.Kind == "enum_constant") }

// Functional is a lambda's or method reference's target: the functional interface type and its method.
type Functional struct {
	Iface  string     `json:"iface"`
	Method *MethodRef `json:"method"`
	MType  string     `json:"mtype"`
}

// Capture is a local variable a lambda or local class reads from its enclosing scope.
type Capture struct {
	Name string `json:"name"`
	T    string `json:"t"`
	Decl *int   `json:"decl"`
}

// TypeParam is a declared type variable with its bounds.
type TypeParam struct {
	Name   string   `json:"name"`
	Bounds []string `json:"bounds"`
}

// Diagnostic is one javac error reported against the unit.
type Diagnostic struct {
	Line    int    `json:"line"`
	Col     int    `json:"col"`
	Code    string `json:"code"`
	Message string `json:"message"`
}

// Node is every tree of the schema: declarations (class kinds, method, ctor, field, enum_constant, initializer),
// statements and expressions share one shape, each kind using its own fields.
type Node struct {
	K        string `json:"k"`
	P        []int  `json:"p"` // [start, end] UTF-16 offsets into the source; -1 when javac has none
	Implicit bool   `json:"implicit"`
	T        string `json:"t"`
	Conv     []string
	Const    *Str   `json:"const"`
	Name     string `json:"name"`
	N        *int   `json:"n"` // the name token's offset
	Sym      *Sym   `json:"sym"`
	Via      string `json:"via"`

	// expressions
	X, L, R, Lhs, Rhs, C, A, B *Node
	I                          *Node `json:"i"` // an index expression's index
	Recv                       *Node `json:"recv"`
	Outer                      *Node `json:"outer"`
	Args                       []*Node
	Dims                       []*Node
	Elems                      []*Node
	Callee                     *MethodRef `json:"callee"`
	Dispatch                   string     `json:"dispatch"`
	Varargs                    bool       `json:"varargs"`
	IType                      string     `json:"itype"`
	TypeArgs                   []string   `json:"typeArgs"`
	Inferred                   map[string]string
	CtorCall                   string      `json:"ctorCall"`
	Class                      string      `json:"class"`
	Fn                         *Functional `json:"fn"`
	Kind                       string      `json:"kind"`
	Target                     *MethodRef  `json:"target"`
	Qualifier                  string      `json:"qualifier"`
	Op                         string      `json:"op"`
	OpClass                    string      `json:"opClass"`
	OpType                     string      `json:"opType"`
	Lit                        string      `json:"lit"`
	Type                       string      `json:"type"`
	Cast                       string      `json:"cast"`
	Pattern                    *Node       `json:"pattern"`
	Captures                   []Capture   `json:"captures"`
	CapturesThis               bool        `json:"capturesThis"`
	BodyKind                   string      `json:"bodyKind"`

	// statements
	Stmts     []*Node
	Init      *Node   `json:"init"`
	Inits     []*Node `json:"inits"`
	Update    []*Node
	Then      *Node `json:"then"`
	Else      *Node `json:"else"`
	Body      *Node `json:"body"`
	Var       *Node `json:"var"`
	Over      string
	Label     string
	Lock      *Node
	Resources []*Node
	Catches   []*Node
	Param     *Node `json:"param"`
	Finally   *Node `json:"finally"`
	Detail    *Node `json:"detail"`
	Cases     []*Node
	Labels    []*Node
	Guard     *Node
	Arrow     bool
	Decl      *Node `json:"decl"`
	Nested    []*Node

	// declarations
	Binary       string `json:"binary"`
	Nesting      string `json:"nesting"`
	Line         int    `json:"line"`
	Flags        []string
	TypeParams   []TypeParam `json:"typeParams"`
	Super        string      `json:"super"`
	Interfaces   []string
	Members      []*Node
	Params       []*Node
	Ret          string `json:"ret"`
	Throws       []string
	Desc         string `json:"desc"` // a method's JVM descriptor, or a field's
	Sig          string `json:"sig"`
	Origin       string `json:"origin"` // mandated: javac declared the member (an implicit constructor, enum values)
	Default      bool   `json:"default"`
	DefaultValue *Node  `json:"defaultValue"`
	Static       bool   `json:"static"`
	Error        string `json:"error"`
}

// Start is the node's start offset, or -1.
func (n *Node) Start() int {
	if n == nil || len(n.P) < 1 {
		return -1
	}
	return n.P[0]
}

// End is the node's end offset, or -1.
func (n *Node) End() int {
	if n == nil || len(n.P) < 2 {
		return -1
	}
	return n.P[1]
}

// Has reports whether the node carries a flag (a modifier).
func (n *Node) Has(flag string) bool {
	for _, f := range n.Flags {
		if f == flag {
			return true
		}
	}
	return false
}

// Children are every node directly under n, in a fixed order (the Walk order).
func (n *Node) Children() []*Node {
	var out []*Node
	add := func(ns ...*Node) {
		for _, c := range ns {
			if c != nil {
				out = append(out, c)
			}
		}
	}
	add(n.Recv, n.Outer, n.X, n.L, n.R, n.Lhs, n.Rhs, n.C, n.A, n.I, n.B, n.Pattern)
	add(n.Args...)
	add(n.Dims...)
	add(n.Elems...)
	add(n.Var, n.Init)
	add(n.Inits...)
	add(n.Update...)
	add(n.Then, n.Else, n.Lock, n.Param, n.Guard)
	add(n.Resources...)
	add(n.Labels...)
	add(n.Params...)
	add(n.Body)
	add(n.Stmts...)
	add(n.Cases...)
	add(n.Catches...)
	add(n.Finally, n.Detail, n.Decl, n.DefaultValue)
	add(n.Nested...)
	add(n.Members...)
	return out
}

// Walk visits n and its descendants depth first; returning false skips a node's children.
func (n *Node) Walk(visit func(*Node) bool) {
	if n == nil || !visit(n) {
		return
	}
	for _, c := range n.Children() {
		c.Walk(visit)
	}
}

// Unit is one compilation unit's file.
type Unit struct {
	Schema       string       `json:"schema"`
	Source       string       `json:"source"`
	Module       string       `json:"module"`
	Package      string       `json:"package"`
	EndPositions bool         `json:"endPositions"`
	Incomplete   bool         `json:"incomplete"`
	Errors       int          `json:"errors"`
	ErrorTypes   int          `json:"errorTypes"`
	Diagnostics  []Diagnostic `json:"diagnostics"`
	// Binaries maps the canonical name of each member type the unit names to its binary name, where they differ
	// (java.util.Map.Entry -> java/util/Map$Entry): a canonical name doesn't say where the package ends.
	Binaries map[string]string `json:"binaries"`
	Types    []*Node           `json:"types"`
}

// Parse reads a unit file's bytes.
func Parse(data []byte) (*Unit, error) {
	var u Unit
	if err := json.Unmarshal(data, &u); err != nil {
		return nil, err
	}
	if u.Schema != Schema {
		return nil, fmt.Errorf("schema %q, want %q", u.Schema, Schema)
	}
	return &u, nil
}

// Read reads a unit file.
func Read(path string) (*Unit, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	u, err := Parse(data)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return u, nil
}

// Clean reports whether javac attributed the unit with no errors.
func (u *Unit) Clean() bool { return u.Errors == 0 && u.ErrorTypes == 0 && !u.Incomplete }

var classKinds = map[string]bool{"class": true, "interface": true, "enum": true, "record": true,
	"annotation_type": true}

// IsClass reports whether a node declares a type.
func (n *Node) IsClass() bool { return classKinds[n.K] }

// Type is the declared type (top-level or member, at any depth) with the canonical name, or nil.
func (u *Unit) Type(name string) *Node {
	var found *Node
	var find func(ns []*Node)
	find = func(ns []*Node) {
		for _, t := range ns {
			if found != nil || !t.IsClass() {
				continue
			}
			if t.Name == name {
				found = t
				return
			}
			find(t.Members)
		}
	}
	find(u.Types)
	return found
}

// Member is the member of a named type (top-level or member type, at any depth) the helper keys as (line, name):
// a method by its name, a constructor by its class's simple name, a field initializer as "=<field>".
func (u *Unit) Member(line int, name string) *Node {
	m, _ := u.MemberIn(line, name)
	return m
}

// MemberIn is Member with the chain of types that declare it, outermost first.
func (u *Unit) MemberIn(line int, name string) (*Node, []*Node) {
	var found *Node
	var chain []*Node
	var find func(ns []*Node, outer []*Node)
	find = func(ns []*Node, outer []*Node) {
		for _, t := range ns {
			if found != nil || !t.IsClass() || t.Nesting == "anonymous" || t.Nesting == "local" {
				continue
			}
			here := append(append([]*Node(nil), outer...), t)
			simple := t.Name[strings.LastIndexByte(t.Name, '.')+1:]
			for _, m := range t.Members {
				if m.Line != line || m.Implicit {
					continue
				}
				switch {
				case m.K == "method" && m.Name == name,
					m.K == "ctor" && name == simple,
					(m.K == "field" || m.K == "enum_constant") && name == "="+m.Name:
					found, chain = m, here
					return
				}
			}
			find(t.Members, here)
		}
	}
	find(u.Types, nil)
	return found, chain
}

// Bounds maps the type variables in scope of a member (its types' and its own) to their first bound, for Erasure.
func Bounds(member *Node, chain []*Node) map[string]string {
	out := map[string]string{}
	add := func(tps []TypeParam) {
		for _, tp := range tps {
			if len(tp.Bounds) > 0 {
				out[tp.Name] = tp.Bounds[0]
			} else {
				out[tp.Name] = "java.lang.Object"
			}
		}
	}
	for _, t := range chain {
		add(t.TypeParams)
	}
	if member != nil {
		add(member.TypeParams)
	}
	return out
}

// Erasure is the erased spelling of a schema type: type arguments dropped, a type variable or capture replaced by
// its first bound when the declaration is known (bounds maps type variable names to their first bound; a name it
// lacks erases to java.lang.Object).
func Erasure(t string, bounds map[string]string) string {
	t = strings.TrimSpace(t)
	dims := ""
	for strings.HasSuffix(t, "[]") {
		dims += "[]"
		t = strings.TrimSpace(t[:len(t)-2])
	}
	if i := strings.IndexByte(t, '<'); i >= 0 {
		// java.util.Map<K,V>.Entry<K,V> erases to java.util.Map.Entry
		var b strings.Builder
		depth := 0
		for _, r := range t {
			switch {
			case r == '<':
				depth++
			case r == '>':
				depth--
			case depth == 0:
				b.WriteRune(r)
			}
		}
		t = b.String()
	}
	if strings.HasPrefix(t, "capture") {
		if i := strings.Index(t, " extends "); i >= 0 {
			return Erasure(t[i+len(" extends "):], bounds) + dims
		}
		return "java.lang.Object" + dims
	}
	if i := strings.IndexByte(t, '&'); i >= 0 {
		t = t[:i]
	}
	if !strings.Contains(t, ".") && !primitive[t] && t != "null" && t != "void" && t != "<error>" && t != "none" {
		// a type variable
		if b, ok := bounds[t]; ok {
			return Erasure(b, nil) + dims
		}
		return "java.lang.Object" + dims
	}
	return t + dims
}

var primitive = map[string]bool{"boolean": true, "byte": true, "short": true, "char": true, "int": true,
	"long": true, "float": true, "double": true}

// Primitive reports whether a schema type is a primitive type.
func Primitive(t string) bool { return primitive[t] }

var qualifiedRe = regexp.MustCompile(`[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)+`)

// DeclaredNames maps every spelling a unit's declarations could write a type with (its simple name, and each
// partly qualified suffix: Entry, Map.Entry) to the qualified type javac resolved, from the declared types, their
// supertypes and their members' signatures. A spelling two different types share maps to "" (ambiguous).
func DeclaredNames(u *Unit) map[string]string {
	out := map[string]string{}
	add := func(t string) {
		for _, q := range qualifiedRe.FindAllString(t, -1) {
			parts := strings.Split(q, ".")
			for i := len(parts) - 1; i >= 1; i-- {
				key := strings.Join(parts[i:], ".")
				if prev, ok := out[key]; ok && prev != q {
					out[key] = ""
				} else if !ok {
					out[key] = q
				}
			}
		}
	}
	var walk func(ns []*Node)
	walk = func(ns []*Node) {
		for _, n := range ns {
			switch {
			case n.IsClass():
				if n.Nesting == "anonymous" || n.Nesting == "local" {
					continue
				}
				add(n.Name)
				add(n.Super)
				for _, i := range n.Interfaces {
					add(i)
				}
				for _, tp := range n.TypeParams {
					for _, b := range tp.Bounds {
						add(b)
					}
				}
				walk(n.Members)
			case n.K == "method" || n.K == "ctor":
				add(n.Ret)
				for _, p := range n.Params {
					add(p.T)
				}
				for _, t := range n.Throws {
					add(t)
				}
				for _, tp := range n.TypeParams {
					for _, b := range tp.Bounds {
						add(b)
					}
				}
			case n.K == "field" || n.K == "enum_constant":
				add(n.T)
			}
		}
	}
	walk(u.Types)
	return out
}
