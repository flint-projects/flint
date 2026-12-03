// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"
	"unicode/utf16"

	"flint/tools/porter/internal/jtree"
)

// JTreeInput is one flint.jtree/1 file the load pass reads: its path (relative to the jtree root, '/'-separated),
// its bytes and the parsed unit.
type JTreeInput struct {
	Path string
	Data []byte
	Unit *jtree.Unit
}

// NewJTreeInput parses one jtree file.
func NewJTreeInput(path string, data []byte) (JTreeInput, error) {
	u, err := jtree.Parse(data)
	if err != nil {
		return JTreeInput{}, fmt.Errorf("%s: %w", path, err)
	}
	return JTreeInput{Path: path, Data: data, Unit: u}, nil
}

// LoadName is the load pass's name.
const LoadName = "load"

// LoadPass is L0 (compiler-ir.md 1.3): flint.jtree/1 to FIR stage J. B0 carries what Phase A's jtree records; the
// element IDs, overridden methods, annotations, Javadoc and body digests the design lists come with B1.
var LoadPass = &Pass{Name: LoadName, Version: 1, Stage: StageJ, Needs: []string{"jtree"}, Gives: []string{"fir"},
	Run: func(s *State) error {
		c, err := Load(s.JTree)
		if err != nil {
			return err
		}
		s.Corpus = c
		return nil
	}}

// Load builds a stage-J corpus from jtree units. A unit javac didn't attribute cleanly is an error; a form the
// loader has no node for becomes a Refused node.
func Load(inputs []JTreeInput) (*Corpus, error) {
	inputs = append([]JTreeInput(nil), inputs...)
	sort.Slice(inputs, func(i, j int) bool { return inputs[i].Path < inputs[j].Path })
	l := &loader{binary: map[string]string{}, corpus: map[string]bool{}, fields: map[string]string{}, kinds: map[string]string{},
		world: map[string]*Symbol{}, members: map[string]string{}}
	c := NewCorpus()
	for _, in := range inputs {
		if !in.Unit.Clean() {
			return nil, fmt.Errorf("%s: javac reported errors; only clean units load", in.Path)
		}
		sum := sha256.Sum256(in.Data)
		c.Header.Inputs = append(c.Header.Inputs, Input{Path: in.Path, SHA256: hex.EncodeToString(sum[:])})
		for canonical, binary := range in.Unit.Binaries {
			l.members[canonical] = strings.ReplaceAll(binary, "/", ".")
		}
	}
	for _, in := range inputs {
		for _, t := range in.Unit.Types {
			l.declare(t, nil)
		}
	}
	for _, in := range inputs {
		l.path = in.Path
		for _, t := range in.Unit.Types {
			l.chain = nil
			decl := l.typeDecl(t, nil)
			decl.By = LoadName
			name := strings.TrimPrefix(decl.Sym, "T:")
			c.Units = append(c.Units, &Unit{Schema: Schema, Name: name, Source: in.Unit.Source,
				Package: in.Unit.Package, Module: in.Unit.Module, Decls: []*Node{decl}})
		}
	}
	if l.failures > 0 {
		more := ""
		if l.failures > len(l.errs) {
			more = fmt.Sprintf("; and %d more", l.failures-len(l.errs))
		}
		return nil, fmt.Errorf("load: %d failures: %s%s", l.failures, strings.Join(l.errs, "; "), more)
	}
	sort.Slice(c.Units, func(i, j int) bool { return c.Units[i].Name < c.Units[j].Name })
	for _, u := range c.Units {
		c.Header.Units = append(c.Header.Units, u.Name)
	}
	for _, s := range l.world {
		c.World.Symbols = append(c.World.Symbols, s)
	}
	sort.Slice(c.World.Symbols, func(i, j int) bool { return c.World.Symbols[i].Sym < c.World.Symbols[j].Sym })
	return c, nil
}

// scope numbers one method's locals: L0 is this in an instance member, then the parameters, then the locals in
// declaration order (lambdas' parameters and locals included). jtree keys a local by its declaration's start offset,
// which two variables of one declaration share, so the key adds the name.
type scope struct {
	locals map[string]string // decl offset + "/" + name -> L<n>
	next   int
}

// typeCtx is one enclosing type while loading: its canonical name, its this type, and the captured variables of a
// local or anonymous class.
type typeCtx struct {
	name     string
	this     string
	captures map[string]string // decl offset + "/" + name -> K<n>
	outer    *scope            // the scope a local or anonymous class is declared in
}

type loader struct {
	binary   map[string]string // canonical name -> binary name, corpus types
	members  map[string]string // canonical name -> binary name, the member types jtree lists (Unit.Binaries)
	corpus   map[string]bool   // binary names of corpus types
	kinds    map[string]string // canonical name -> jtree kind, corpus types
	fields   map[string]string // owner canonical name + "." + field name -> F: symbol, corpus fields
	world    map[string]*Symbol
	errs     []string // the first 20 failures
	failures int      // every failure
	path     string   // the jtree file being loaded

	chain []*typeCtx
	scope *scope
}

func (l *loader) fail(n *jtree.Node, format string, args ...any) {
	l.failures++
	if len(l.errs) < 20 {
		l.errs = append(l.errs, fmt.Sprintf("%s: offset %d: ", l.path, n.Start())+fmt.Sprintf(format, args...))
	}
}

// declare records every corpus type's binary name and every corpus field's symbol, before any body loads.
func (l *loader) declare(t *jtree.Node, outer []*jtree.Node) {
	t.Walk(func(n *jtree.Node) bool {
		if n.IsClass() {
			l.binary[n.Name] = strings.ReplaceAll(n.Binary, "/", ".")
			l.corpus[l.binary[n.Name]] = true
			l.kinds[n.Name] = n.K
		}
		return true
	})
	var walk func(t *jtree.Node, chain []*jtree.Node)
	walk = func(t *jtree.Node, chain []*jtree.Node) {
		chain = append(chain, t)
		for _, m := range t.Members {
			switch {
			case m.K == "field" || m.K == "enum_constant":
				if m.Desc != "" {
					l.fields[t.Name+"."+m.Name] = "F:" + l.bin(t.Name) + "." + m.Name + ":" + m.Desc
				} else {
					l.fields[t.Name+"."+m.Name] = l.fieldSym(t.Name, m.Name, m.T, jtree.Bounds(nil, chain))
				}
			case m.IsClass():
				walk(m, chain)
			}
		}
		// local and anonymous classes inside bodies
		for _, m := range t.Members {
			if m.IsClass() {
				continue
			}
			m.Walk(func(n *jtree.Node) bool {
				if n != m && n.IsClass() {
					walk(n, chain)
					return false
				}
				return true
			})
		}
	}
	walk(t, outer)
}

func (l *loader) bin(canonical string) string {
	if b, ok := l.binary[canonical]; ok {
		return b
	}
	if b, ok := l.members[canonical]; ok {
		return b
	}
	return canonical
}

func (l *loader) typeText() typeText {
	return typeText{binary: l.bin, seen: func(b string) { l.external("T:"+b, "type") }}
}

// sig converts a jtree type, recording each external class it names in the world.
func (l *loader) sig(n *jtree.Node, t string) string {
	if t == "" || t == "none" {
		return ""
	}
	s, err := l.typeText().sig(t)
	if err != nil {
		l.fail(n, "%v", err)
	}
	return s
}

// external records a symbol outside the corpus.
func (l *loader) external(sym, kind string, mods ...string) {
	if l.isCorpus(sym) {
		return
	}
	if s, ok := l.world[sym]; ok {
		s.Mods = mergeMods(s.Mods, mods)
		return
	}
	l.world[sym] = &Symbol{Sym: sym, Kind: kind, Mods: mergeMods(nil, mods)}
}

func mergeMods(a, b []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, m := range append(append([]string(nil), a...), b...) {
		if !seen[m] {
			seen[m] = true
			out = append(out, m)
		}
	}
	sort.Strings(out)
	return out
}

// isCorpus reports whether a T:, F: or M: symbol's owner is a corpus type.
func (l *loader) isCorpus(sym string) bool {
	owner := sym[2:]
	switch sym[:2] {
	case "F:", "M:":
		if i := strings.IndexAny(owner, "(:"); i >= 0 {
			owner = owner[:i]
		}
		owner = owner[:strings.LastIndexByte(owner, '.')]
	}
	return l.corpus[owner]
}

func (l *loader) typeSym(canonical string) string { return "T:" + l.bin(canonical) }

func (l *loader) fieldSym(owner, name, t string, bounds map[string]string) string {
	tt := typeText{binary: l.bin}
	s, err := tt.sig(t)
	if err != nil {
		s = "?"
	}
	b := map[string]string{}
	for k, v := range bounds {
		if bs, err := tt.sig(v); err == nil {
			b[k] = bs
		}
	}
	return "F:" + l.bin(owner) + "." + name + ":" + Erase(s, b)
}

func (l *loader) methodSym(m *jtree.MethodRef) string {
	return "M:" + l.bin(m.Owner) + "." + m.Name + m.Desc
}

// methodRef is a referenced method's symbol, recorded in the world when its owner is external.
func (l *loader) methodRef(m *jtree.MethodRef) string {
	sym := l.methodSym(m)
	var mods []string
	if m.Static {
		mods = append(mods, "static")
	}
	if m.Varargs {
		mods = append(mods, "varargs")
	}
	if m.Interface {
		mods = append(mods, "interface")
	}
	l.external(sym, "method", mods...)
	l.external(l.typeSym(m.Owner), "type")
	return sym
}

// fieldRef is a referenced field's symbol: the corpus declaration's, or one recorded in the world with javac's
// descriptor (a field typed by a bounded type variable erases to its bound).
func (l *loader) fieldRef(n *jtree.Node, s *jtree.Sym) string {
	if sym, ok := l.fields[s.Owner+"."+s.Name]; ok {
		return sym
	}
	if _, ok := l.binary[s.Owner]; ok {
		l.fail(n, "field %s.%s has no declaration in the corpus", s.Owner, s.Name)
	}
	sym := l.fieldSym(s.Owner, s.Name, s.T, nil)
	if s.Desc != "" {
		sym = "F:" + l.bin(s.Owner) + "." + s.Name + ":" + s.Desc
	}
	var mods []string
	if s.Static {
		mods = append(mods, "static")
	}
	if s.Final {
		mods = append(mods, "final")
	}
	l.external(sym, "field", mods...)
	l.external(l.typeSym(s.Owner), "type")
	return sym
}

// at gives a FIR node jtree's position.
func at(n *jtree.Node, f *Node) *Node {
	if len(n.P) == 2 && !(n.P[0] < 0 && n.P[1] < 0) {
		f.P = []int{n.P[0], n.P[1]}
	}
	f.Implicit = n.Implicit
	return f
}

func (l *loader) declLocal(n *jtree.Node, name string) string {
	if l.scope == nil {
		l.fail(n, "local %s outside a method", name)
		return ""
	}
	sym := "L" + strconv.Itoa(l.scope.next)
	l.scope.next++
	l.scope.locals[strconv.Itoa(n.Start())+"/"+name] = sym
	return sym
}

func (l *loader) lookupLocal(n *jtree.Node, name string, decl *int) string {
	if decl == nil {
		l.fail(n, "local %s without a declaration offset", name)
		return ""
	}
	key := strconv.Itoa(*decl) + "/" + name
	if l.scope != nil {
		if sym, ok := l.scope.locals[key]; ok {
			return sym
		}
	}
	for i := len(l.chain) - 1; i >= 0; i-- {
		if sym, ok := l.chain[i].captures[key]; ok {
			return sym
		}
	}
	l.fail(n, "local %s (declared at %d) is not in scope", name, *decl)
	return ""
}

// ---- declarations ----

var javaKinds = map[string]string{"class": "class", "interface": "interface", "enum": "enum", "record": "record",
	"annotation_type": "annotation"}

func (l *loader) typeDecl(t *jtree.Node, outer *jtree.Node) *Node {
	sym := l.typeSym(t.Name)
	nesting := map[string]string{"top_level": "top", "local": "local", "anonymous": "anonymous"}[t.Nesting]
	if t.Nesting == "member" {
		nesting = "inner"
		if t.Has("static") || t.K != "class" || outer != nil && (outer.K == "interface" || outer.K == "annotation_type") {
			nesting = "static"
		}
	}
	d := at(t, &Node{K: "Type", Sym: sym, Name: t.Name, JavaKind: javaKinds[t.K], Nesting: nesting, Line: t.Line,
		Mods: t.Flags, CapturesThis: t.CapturesThis})
	if t.Super != "" {
		d.Super = l.sig(t, t.Super)
	}
	for _, i := range t.Interfaces {
		d.Interfaces = append(d.Interfaces, l.sig(t, i))
	}
	d.TypeParams = l.typeParams(t, sym, t.TypeParams)
	ctx := &typeCtx{name: t.Name, this: l.thisType(t), outer: l.scope}
	if len(t.Captures) > 0 {
		ctx.captures = map[string]string{}
		for i, c := range t.Captures {
			d.Captures = append(d.Captures, l.lookupLocal(t, c.Name, c.Decl))
			ctx.captures[strconv.Itoa(*c.Decl)+"/"+c.Name] = "K" + strconv.Itoa(i)
		}
	}
	l.chain = append(l.chain, ctx)
	saved := l.scope
	l.scope = nil
	for _, m := range t.Members {
		if mem := l.member(m, t); mem != nil {
			d.Members = append(d.Members, mem)
		}
	}
	l.scope = saved
	l.chain = l.chain[:len(l.chain)-1]
	return d
}

// thisType is the type of this inside t: the class with its own type variables as arguments.
func (l *loader) thisType(t *jtree.Node) string {
	text := t.Name
	if len(t.TypeParams) > 0 {
		var names []string
		for _, tp := range t.TypeParams {
			names = append(names, tp.Name)
		}
		text += "<" + strings.Join(names, ",") + ">"
	}
	return l.sig(t, text)
}

func (l *loader) typeParams(n *jtree.Node, owner string, tps []jtree.TypeParam) []*Node {
	var out []*Node
	for i, tp := range tps {
		p := &Node{K: "TypeParam", Sym: "V:" + owner + "/" + strconv.Itoa(i), Name: tp.Name}
		if len(n.P) == 2 {
			p.P = []int{n.P[0], n.P[1]} // jtree gives type parameters no position: the declaration's
		}
		for _, b := range tp.Bounds {
			p.Bounds = append(p.Bounds, l.sig(n, b))
		}
		out = append(out, p)
	}
	return out
}

func (l *loader) member(m *jtree.Node, owner *jtree.Node) *Node {
	if m.IsClass() {
		return l.typeDecl(m, owner)
	}
	inInterface := owner.K == "interface" || owner.K == "annotation_type"
	switch m.K {
	case "field":
		l.scope = newScope(!m.Has("static") && !inInterface)
		f := at(m, &Node{K: "Field", Sym: l.fields[owner.Name+"."+m.Name], Name: m.Name, Type: l.sig(m, m.T),
			Mods: m.Flags, Line: m.Line})
		if m.Const != nil {
			f.C = l.constant(m, *m.Const, m.T)
		}
		f.Init = l.expr(m.Init)
		return f
	case "enum_constant":
		l.scope = newScope(false)
		return at(m, &Node{K: "EnumConstant", Sym: l.fields[owner.Name+"."+m.Name], Name: m.Name, Line: m.Line,
			Init: l.expr(m.Init)})
	case "initializer":
		l.scope = newScope(!m.Static)
		return at(m, &Node{K: "Init", Static: m.Static, Line: m.Line, Body: l.stmt(m.Body)})
	case "method", "ctor":
		return l.method(m, owner, !m.Has("static"))
	}
	return at(m, &Node{K: "Refused", Form: "jtree member " + m.K, Line: m.Line})
}

func newScope(instance bool) *scope {
	s := &scope{locals: map[string]string{}}
	if instance {
		s.next = 1 // L0 is this
	}
	return s
}

func (l *loader) method(m *jtree.Node, owner *jtree.Node, instance bool) *Node {
	sym := "M:" + l.bin(owner.Name) + "." + m.Name + m.Desc
	role := "method"
	if m.K == "ctor" {
		role = "ctor"
	}
	mods := m.Flags
	if m.Default && !contains(mods, "default") {
		mods = append(append([]string(nil), mods...), "default")
	}
	d := at(m, &Node{K: "Method", Sym: sym, Name: m.Name, Role: role, Mods: mods, Line: m.Line, Varargs: m.Varargs,
		Origin: m.Origin})
	d.TypeParams = l.typeParams(m, sym, m.TypeParams)
	l.scope = newScope(instance)
	for i, p := range m.Params {
		d.Params = append(d.Params, l.param(p, m.Varargs && i == len(m.Params)-1))
	}
	if m.K == "method" {
		d.Returns = l.sig(m, m.Ret)
	}
	for _, t := range m.Throws {
		d.Throws = append(d.Throws, l.sig(m, t))
	}
	if m.Body != nil {
		d.Body = l.stmt(m.Body)
	}
	return d
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

func (l *loader) param(p *jtree.Node, varargs bool) *Node {
	return at(p, &Node{K: "Param", Local: l.declLocal(p, p.Name), Name: p.Name, Type: l.sig(p, p.T), Mods: p.Flags,
		Varargs: varargs})
}

// ---- constants ----

// constant is a jtree constant in FIR's text (the oracle's body.Value convention): integral and char values in
// decimal, booleans as true or false, float and double as f:/d: and the decimal Float.floatToIntBits /
// Double.doubleToLongBits, strings as s: and their UTF-16 units in lower-case hex joined by spaces.
func (l *loader) constant(n *jtree.Node, js jtree.Str, javaType string) string {
	value := string(js)
	switch javaType {
	case "byte", "short", "char", "int", "long", "boolean":
		return value
	case "float":
		f, err := parseJavaFloat(value, 32)
		if err != nil {
			l.fail(n, "float constant %q: %v", value, err)
		}
		bits := math.Float32bits(float32(f))
		if f != f {
			bits = 0x7fc00000
		}
		return "f:" + strconv.FormatInt(int64(int32(bits)), 10)
	case "double":
		f, err := parseJavaFloat(value, 64)
		if err != nil {
			l.fail(n, "double constant %q: %v", value, err)
		}
		bits := math.Float64bits(f)
		if f != f {
			bits = 0x7ff8000000000000
		}
		return "d:" + strconv.FormatInt(int64(bits), 10)
	case "java.lang.String":
		return unitsConst(js.UTF16())
	}
	l.fail(n, "constant of type %s", javaType)
	return ""
}

// StringConst is a string constant's FIR text: "s:" and its UTF-16 units in lower-case hex, joined by spaces.
func StringConst(s string) string { return unitsConst(utf16.Encode([]rune(s))) }

// unitsConst is the FIR text of a string constant's UTF-16 units, lone surrogates included.
func unitsConst(units []uint16) string {
	parts := make([]string, len(units))
	for i, u := range units {
		parts[i] = strconv.FormatUint(uint64(u), 16)
	}
	return "s:" + strings.Join(parts, " ")
}

// StringUnits reads a string constant's FIR text (StringConst's form) back into its UTF-16 units.
func StringUnits(c string) ([]uint16, bool) {
	hex, ok := strings.CutPrefix(c, "s:")
	if !ok {
		return nil, false
	}
	var units []uint16
	for _, h := range strings.Fields(hex) {
		u, err := strconv.ParseUint(h, 16, 16)
		if err != nil || strconv.FormatUint(u, 16) != h {
			return nil, false
		}
		units = append(units, uint16(u))
	}
	return units, true
}

func parseJavaFloat(s string, bits int) (float64, error) {
	switch s {
	case "NaN":
		return math.NaN(), nil
	case "Infinity":
		return math.Inf(1), nil
	case "-Infinity":
		return math.Inf(-1), nil
	}
	return strconv.ParseFloat(s, bits)
}
