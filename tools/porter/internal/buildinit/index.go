// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package buildinit is build-time class initialization for the Java-to-D compiler (graalvm-design.md section 7,
// slices G4, G5 and G8): a class's static initializer runs at build time only where the analysis proves it safe, and
// its values become D source (enum, static immutable, or a static object graph built at compile time through
// generated snapshot constructors).
//
// The pipeline over a stage-J corpus (the load pass's FIR):
//   - Index: the corpus's types, methods and fields, and the class-hierarchy (CHA) call targets;
//   - Effects: an A3-lite summary per method (and per exact receiver type for calls on `this`), over the CHA graph;
//   - Classify: per class with a static initializer, build or runtime with reasons (rules S1-S10), and per field
//     the form S0-S4 or another rule (handle, mutable, templated);
//   - Simulate: tier 1, an interpreter of <clinit> over stage J for a closed subset;
//   - Temurin: tier 2, the pinned JVM initializes the build classes and walks their static fields into the canonical
//     snapshot, then a perturbation run under a different environment must give the same bytes;
//   - Emit: the D forms of the snapshot (S1 and S2) per D module.
//
// Temurin never promotes: it runs only for classes the analysis classified build, and can only demote them.
package buildinit

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// Type is one corpus type.
type Type struct {
	Sym    string   // T:binary
	Node   *ir.Node // its Type declaration
	Unit   *ir.Unit
	Outer  *Type
	Super  string   // T: of its superclass ("" for Object, interfaces, or a superclass outside the corpus and Object)
	Ifaces []string // T: of its superinterfaces
	Subs   []string // T: of its direct subtypes in the corpus, sorted

	Methods map[string]*ir.Node // name+erased parameter descriptor -> declaration
	Fields  []*ir.Node          // its fields, in source order
}

// Binary is the type's binary name.
func (t *Type) Binary() string { return strings.TrimPrefix(t.Sym, "T:") }

// Interface reports whether the type is an interface (or annotation).
func (t *Type) Interface() bool {
	return t.Node.JavaKind == "interface" || t.Node.JavaKind == "annotation"
}

// Enum reports whether the type is a Java enum.
func (t *Type) Enum() bool { return t.Node.JavaKind == "enum" }

// Index is the corpus's declarations by symbol.
type Index struct {
	Corpus  *ir.Corpus
	Types   map[string]*Type    // T: -> type
	Methods map[string]*ir.Node // M: -> declaration
	Owner   map[*ir.Node]*Type  // method or field declaration -> its type
	Fields  map[string]*ir.Node // F: -> declaration
	order   []string            // type symbols, sorted
}

// NewIndex indexes a stage-J corpus.
func NewIndex(c *ir.Corpus) *Index {
	x := &Index{Corpus: c, Types: map[string]*Type{}, Methods: map[string]*ir.Node{}, Owner: map[*ir.Node]*Type{},
		Fields: map[string]*ir.Node{}}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				x.addType(u, d, nil)
			}
		}
	}
	for _, t := range x.Types {
		x.order = append(x.order, t.Sym)
	}
	sort.Strings(x.order)
	for _, s := range x.order {
		t := x.Types[s]
		if t.Super != "" {
			if p := x.Types[t.Super]; p != nil {
				p.Subs = append(p.Subs, t.Sym)
			}
		}
		for _, i := range t.Ifaces {
			if p := x.Types[i]; p != nil {
				p.Subs = append(p.Subs, t.Sym)
			}
		}
	}
	return x
}

// Sorted are the type symbols in order.
func (x *Index) Sorted() []string { return x.order }

func (x *Index) addType(u *ir.Unit, n *ir.Node, outer *Type) {
	t := &Type{Sym: n.Sym, Node: n, Unit: u, Outer: outer, Methods: map[string]*ir.Node{}}
	if n.Super != "" {
		if s := TypeOfSig(n.Super); s != "T:java.lang.Object" {
			t.Super = s
		}
	}
	for _, i := range n.Interfaces {
		t.Ifaces = append(t.Ifaces, TypeOfSig(i))
	}
	x.Types[t.Sym] = t
	for _, m := range n.Members {
		switch m.K {
		case "Type":
			x.addType(u, m, t)
		case "Method":
			x.Methods[m.Sym] = m
			x.Owner[m] = t
			if _, name, desc := SplitMethod(m.Sym); name != "" {
				t.Methods[name+params(desc)] = m
			}
		case "Field":
			x.Fields[m.Sym] = m
			x.Owner[m] = t
			t.Fields = append(t.Fields, m)
		case "EnumConstant":
			x.Owner[m] = t
		}
	}
	// local and anonymous classes inside bodies are types too: their methods are reachable through `new`
	for _, m := range n.Members {
		if m.K != "Method" && m.K != "Init" && m.K != "Field" && m.K != "EnumConstant" {
			continue
		}
		ir.Walk(m, "", func(_ string, c *ir.Node) bool {
			if c == m {
				return true
			}
			if c.K == "Type" {
				x.addType(u, c, t)
				return false
			}
			return true
		})
	}
}

// TypeOfSig is the T: symbol of a class signature (type arguments dropped; Ljava/util/Map<..>.Entry<..>; is
// java.util.Map$Entry), or "" for a primitive, an array or a type variable.
func TypeOfSig(sig string) string {
	if !strings.HasPrefix(sig, "L") {
		return ""
	}
	e := ir.Erase(sig, nil)
	return "T:" + strings.ReplaceAll(strings.TrimSuffix(strings.TrimPrefix(e, "L"), ";"), "/", ".")
}

// SplitMethod splits M:owner.name(desc)ret into the owner's T: symbol, the name and the descriptor.
func SplitMethod(sym string) (owner, name, desc string) {
	s, ok := strings.CutPrefix(sym, "M:")
	if !ok {
		return "", "", ""
	}
	paren := strings.IndexByte(s, '(')
	if paren < 0 {
		return "", "", ""
	}
	dot := strings.LastIndexByte(s[:paren], '.')
	if dot < 0 {
		return "", "", ""
	}
	return "T:" + s[:dot], s[dot+1 : paren], s[paren:]
}

// SplitField splits F:owner.name:desc into the owner's T: symbol, the name and the descriptor.
func SplitField(sym string) (owner, name, desc string) {
	s, ok := strings.CutPrefix(sym, "F:")
	if !ok {
		return "", "", ""
	}
	colon := strings.LastIndexByte(s, ':')
	if colon < 0 {
		return "", "", ""
	}
	dot := strings.LastIndexByte(s[:colon], '.')
	if dot < 0 {
		return "", "", ""
	}
	return "T:" + s[:dot], s[dot+1 : colon], s[colon+1:]
}

// params is a method descriptor's parameter part: (II)V -> (II).
func params(desc string) string {
	if i := strings.IndexByte(desc, ')'); i >= 0 {
		return desc[:i+1]
	}
	return desc
}

// mods reports whether a declaration has a modifier.
func hasMod(n *ir.Node, m string) bool {
	for _, x := range n.Mods {
		if x == m {
			return true
		}
	}
	return false
}

// Closed reports whether a type's hierarchy is closed in library mode (graalvm-design.md 4.1): no class outside the
// analysis can extend it. Java final, an enum or record, a private or package-private type (or one nested in such a
// type), a local or anonymous class, or a JDK-internal package.
func (x *Index) Closed(t *Type) bool {
	pkg := t.Binary()
	if strings.HasPrefix(pkg, "sun.") || strings.HasPrefix(pkg, "jdk.internal.") {
		return true
	}
	switch {
	case hasMod(t.Node, "final"), t.Enum(), t.Node.JavaKind == "record", hasMod(t.Node, "sealed"),
		t.Node.Nesting == "local", t.Node.Nesting == "anonymous":
		return true
	}
	for o := t; o != nil; o = o.Outer {
		if !hasMod(o.Node, "public") && !hasMod(o.Node, "protected") {
			return true
		}
	}
	return false
}

// Cone is a type and its transitive subtypes in the corpus, sorted.
func (x *Index) Cone(sym string) []string {
	seen := map[string]bool{}
	var walk func(string)
	walk = func(s string) {
		if seen[s] {
			return
		}
		seen[s] = true
		if t := x.Types[s]; t != nil {
			for _, c := range t.Subs {
				walk(c)
			}
		}
	}
	walk(sym)
	out := make([]string, 0, len(seen))
	for s := range seen {
		out = append(out, s)
	}
	sort.Strings(out)
	return out
}

// Resolve is the implementation a virtual call of key (name+parameter descriptor) dispatches to on an object of
// exact type sym: the nearest declaration with a body, superclasses first, then default methods of interfaces.
func (x *Index) Resolve(sym, key string) *ir.Node {
	for t := x.Types[sym]; t != nil; t = x.Types[t.Super] {
		if m := t.Methods[key]; m != nil && m.Body != nil && !hasMod(m, "static") {
			return m
		}
		if t.Super == "" {
			break
		}
	}
	// default methods: breadth-first over the interfaces, most specific first
	seen := map[string]bool{}
	queue := []string{}
	for t := x.Types[sym]; t != nil; t = x.Types[t.Super] {
		queue = append(queue, t.Ifaces...)
		if t.Super == "" {
			break
		}
	}
	for len(queue) > 0 {
		s := queue[0]
		queue = queue[1:]
		if seen[s] {
			continue
		}
		seen[s] = true
		t := x.Types[s]
		if t == nil {
			continue
		}
		if m := t.Methods[key]; m != nil && m.Body != nil && !hasMod(m, "static") {
			return m
		}
		queue = append(queue, t.Ifaces...)
	}
	return nil
}

// Targets are the CHA targets of a virtual or interface call of sym on a receiver whose static type is sym's owner:
// the implementation each type of the owner's cone dispatches to, deduplicated and sorted by symbol. open reports
// that a class outside the analysis may supply another target (library mode: an open type in the cone that doesn't
// make the method final).
func (x *Index) Targets(sym string) (targets []*ir.Node, open bool) {
	owner, name, desc := SplitMethod(sym)
	key := name + params(desc)
	if x.Types[owner] == nil {
		return nil, true
	}
	seen := map[*ir.Node]bool{}
	for _, s := range x.Cone(owner) {
		t := x.Types[s]
		if t == nil {
			continue
		}
		m := x.Resolve(s, key)
		if !t.Interface() && !hasMod(t.Node, "abstract") {
			if m != nil && !seen[m] {
				seen[m] = true
				targets = append(targets, m)
			}
		}
		if !x.Closed(t) && (m == nil || !hasMod(m, "final")) {
			open = true
		}
	}
	sort.Slice(targets, func(i, j int) bool { return targets[i].Sym < targets[j].Sym })
	return targets, open
}
