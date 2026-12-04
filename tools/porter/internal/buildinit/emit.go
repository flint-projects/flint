// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"
	utf16x "unicode/utf16"

	"flint/tools/porter/internal/ir"
)

// The D forms of a snapshot (graalvm-design.md 7.4, as G8's probe settled them on DMD 2.114 and LDC 1.43):
//
//   - S1: a primitive, String or null static is a manifest constant (`enum T NAME = v;`), a primitive array read
//     only by element and length is `static immutable T[] NAME = [..];`.
//   - S2: every root of a D module lives in one private, thread-local holder struct initialized at compile time by
//     one expression (or one CTFE function when objects are shared or cyclic), so the objects land in .data, one
//     object per Java object across the module's roots, and no module constructor runs. A getter with the field's
//     own name reads it. The holder is a struct because DMD and LDC reject a thread-local class reference with a
//     static initializer ("is a thread-local class and cannot have a static initializer"), not a struct holding one.
//     Every thread's copy of the holder points at the same objects, so Java's single identity holds.
//   - Each class an object graph instantiates gets a snapshot constructor, a `()` template that costs nothing
//     unless a snapshot uses it: `package(flint) this()(SnapshotTag, fields...) pure nothrow @nogc`.
//
// What D can't express is refused to S3 by the emitter with a reason: an array two references share (D duplicates
// array literals), an object of another module's graph (CTFE can't read another module's static), a class with no
// D spelling, a back edge into a private field of another module. Readers of an S2 static aren't `pure` (V4: a pure
// function can't read mutable static data).

// SnapshotTagModule is the support module that declares SnapshotTag in the compiled tree: the tree's runtime prefix's
// (compile-library sets it, C7: flint.java.internal.compiled once a type is cut over).
var SnapshotTagModule = "flint.jdk.internal.snapshot"

// SnapshotTagText is SnapshotTagSource under the current SnapshotTagModule.
func SnapshotTagText() string {
	return strings.Replace(SnapshotTagSource, "module flint.jdk.internal.snapshot;", "module "+SnapshotTagModule+";", 1)
}

// SnapshotTagSource is that module's text.
const SnapshotTagSource = `// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

/// Build-time class initialization (graalvm-design.md 7.4): the tag that selects a generated snapshot constructor.
module flint.jdk.internal.snapshot;

@safe:

/// Selects a snapshot constructor: only the compiler's static data calls one.
struct SnapshotTag
{
}
`

// Names spells the compiled tree's D names; the whole-library compile implements it from its stage-L declarations.
type Names interface {
	// Type is a class's D spelling where the snapshot names it ("" when the tree doesn't declare it).
	Type(sym string) string
	// Field is a field's D name and D type ("" when the tree doesn't declare it).
	Field(sym string) (name, dtype string)
	// Module is the D module a top-level class prints into.
	Module(sym string) string
}

// Owners is an optional Names: a class's spelling as the owner of its statics (their getters and holder slots), where
// it may differ from Type, its spelling as a value. A generic class owns statics (one per Java class, as the getter
// inside the D template returns one holder slot) but has no instance spelling without type arguments.
type Owners interface {
	Owner(sym string) string
}

// ownerOf is a class's owner spelling: Names' Owner when it has one, else its Type.
func ownerOf(n Names, sym string) string {
	if o, ok := n.(Owners); ok {
		return o.Owner(sym)
	}
	return n.Type(sym)
}

// JavaNames is the plain spelling: a class by its simple binary name with '$' dropped (Outer$Inner is OuterInner,
// compile-library's R13 spelling), a field by its Java name, types by the rulebook's primitive map, String as
// string, and the module as flint.jdk.<package>.<lower-case name>.
type JavaNames struct{ X *Index }

func (n JavaNames) Type(sym string) string {
	b := strings.TrimPrefix(sym, "T:")
	b = b[strings.LastIndexByte(b, '.')+1:]
	return strings.ReplaceAll(b, "$", "")
}

func (n JavaNames) Field(sym string) (string, string) {
	_, name, desc := SplitField(sym)
	return name, n.dType(desc)
}

func (n JavaNames) Module(sym string) string {
	b := strings.TrimPrefix(sym, "T:")
	dot := strings.LastIndexByte(b, '.')
	return "flint.jdk." + b[:dot] + "." + strings.ToLower(strings.ReplaceAll(b[dot+1:], "$", ""))
}

var dPrims = map[byte]string{'Z': "bool", 'B': "byte", 'S': "short", 'C': "wchar", 'I': "int", 'J': "long",
	'F': "float", 'D': "double"}

func (n JavaNames) dType(desc string) string {
	switch {
	case len(desc) == 1:
		return dPrims[desc[0]]
	case strings.HasPrefix(desc, "["):
		return n.dType(desc[1:]) + "[]"
	case desc == "Ljava/lang/String;":
		return "string"
	case desc == "Ljava/lang/Object;":
		return "Object"
	}
	return n.Type(TypeOfSig(desc))
}

// NamesFile is a names table (flint.init-names/1): the compiled tree's spellings where they differ from JavaNames'
// (R19 renames, R13 hoisting, template instances). The whole-library compile writes it from its stage L until it
// implements Names in Go.
type NamesFile struct {
	Schema  string               `json:"schema"`
	Types   map[string]string    `json:"types,omitempty"`   // T: -> D spelling
	Fields  map[string][2]string `json:"fields,omitempty"`  // F: -> [D name, D type]
	Modules map[string]string    `json:"modules,omitempty"` // top-level T: -> D module
	// Owners are the classes whose statics the tree declares but that have no value spelling (generic classes)
	Owners map[string]string `json:"owners,omitempty"`
	Plain  JavaNames         `json:"-"`
}

// Owner is a class's spelling as the owner of its statics.
func (n *NamesFile) Owner(sym string) string {
	if v := n.Owners[sym]; v != "" {
		return v
	}
	return n.Type(sym)
}

func (n *NamesFile) Type(sym string) string {
	if v, ok := n.Types[sym]; ok {
		return v
	}
	return n.Plain.Type(sym)
}

func (n *NamesFile) Field(sym string) (string, string) {
	if v, ok := n.Fields[sym]; ok {
		return v[0], v[1]
	}
	return n.Plain.Field(sym)
}

func (n *NamesFile) Module(sym string) string {
	if v, ok := n.Modules[sym]; ok {
		return v
	}
	return n.Plain.Module(sym)
}

// ModuleForms is one D module's snapshot declarations.
type ModuleForms struct {
	Module  string            // the D module
	Members map[string]string // T: -> the D members to add to that class: S1 constants, S2 getters, snapshot ctors
	Holder  string            // module-level D: the holder struct and its compile-time initializer ("" without S2)
	Imports []string          // the modules the declarations need beyond the module's own
}

// Text is the module's declarations as one block (for review and the probe compile).
func (m *ModuleForms) Text() string {
	var b strings.Builder
	fmt.Fprintf(&b, "// module %s\n", m.Module)
	for _, imp := range m.Imports {
		fmt.Fprintf(&b, "import %s;\n", imp)
	}
	classes := make([]string, 0, len(m.Members))
	for c := range m.Members {
		classes = append(classes, c)
	}
	sort.Strings(classes)
	for _, c := range classes {
		fmt.Fprintf(&b, "\n// members of %s\n%s", c, m.Members[c])
	}
	if m.Holder != "" {
		fmt.Fprintf(&b, "\n%s", m.Holder)
	}
	return b.String()
}

// EmitModules is each D module's snapshot declarations under a names table (nil: the plain spelling).
func EmitModules(r *Result, names Names) (map[string]string, error) {
	if names == nil {
		names = JavaNames{r.Index}
	}
	forms := r.Emit(names)
	out := map[string]string{}
	for k, m := range forms {
		out[k] = m.Text()
	}
	return out, nil
}

// emitter builds one run's D forms.
type emitter struct {
	r       *Result
	names   Names
	mods    map[string]*ModuleForms
	ctors   map[string]bool // T: whose snapshot constructor is emitted
	refuse  map[string]string
	current string // the module being emitted
	// emitted are the statics declared as static data (S1, S2 roots, aliases), aliases the getters that return another
	// class's static: an alias whose target isn't static data is refused (its getter would call a run-time one)
	emitted map[string]bool
	aliases []*alias
}

// alias is a root whose value is another class's static or an enum constant, read through that class's getter.
type alias struct {
	fp     *FieldPlan
	module string
	class  string
	target string
	getter string
}

// Emit decides the D forms of every S1 and S2 field and returns them by D module; a field the D forms can't hold
// becomes S3 in the plan, with the reason.
func (r *Result) Emit(names Names) map[string]*ModuleForms {
	if names == nil {
		names = JavaNames{r.Index}
	}
	e := &emitter{r: r, names: names, mods: map[string]*ModuleForms{}, ctors: map[string]bool{},
		emitted: map[string]bool{}}
	byModule := map[string][]*ClassPlan{}
	var modules []string
	for _, cp := range r.Plan.Classes {
		if cp.Init != InitBuild {
			continue
		}
		top := r.Index.Types[cp.Class]
		for top.Outer != nil {
			top = top.Outer
		}
		m := names.Module(top.Sym)
		if byModule[m] == nil {
			modules = append(modules, m)
		}
		byModule[m] = append(byModule[m], cp)
	}
	sort.Strings(modules)
	for _, m := range modules {
		e.module(m, byModule[m])
	}
	e.settleAliases()
	return e.mods
}

// settleAliases refuses every alias whose target isn't static data, until none is left: its getter would call the
// target's run-time getter (B45's, CL75's), which allocates and may throw.
func (e *emitter) settleAliases() {
	for _, a := range e.aliases {
		e.emitted[a.fp.Field] = true
	}
	for changed := true; changed; {
		changed = false
		for _, a := range e.aliases {
			if !e.emitted[a.fp.Field] || e.emitted[a.target] {
				continue
			}
			e.emitted[a.fp.Field] = false
			e.demote(a.fp, "it is "+a.target+", which isn't static data")
			mf := e.mods[a.module]
			mf.Members[a.class] = strings.Replace(mf.Members[a.class], a.getter, "", 1)
			changed = true
		}
	}
}

func (e *emitter) mod(name string) *ModuleForms {
	m := e.mods[name]
	if m == nil {
		m = &ModuleForms{Module: name, Members: map[string]string{}}
		e.mods[name] = m
	}
	return m
}

// root is one S2 static of a module.
type s2root struct {
	cp    *ClassPlan
	fp    *FieldPlan
	cs    *ClassSnap
	value string
	slot  string // its holder member
}

func (e *emitter) module(name string, classes []*ClassPlan) {
	e.current = name
	mf := e.mod(name)
	var roots []*s2root
	for _, cp := range classes {
		cs := e.r.Snapshot.Class(cp.Class)
		for _, fp := range cp.Fields {
			if cs == nil || (fp.Form != FormS1 && fp.Form != FormS2) {
				continue
			}
			sf := cs.Field(fp.Field)
			if sf == nil {
				continue
			}
			fd := e.r.Index.Fields[fp.Field]
			dname, dtype := e.names.Field(fp.Field)
			if dname == "" {
				e.demote(fp, "the compiled tree doesn't declare the field")
				continue
			}
			if ownerOf(e.names, cp.Class) == "" {
				// a class the tree refuses (a generic one owns its statics through Owner)
				e.demote(fp, "the compiled tree doesn't declare its class as one D type")
				continue
			}
			switch {
			case fp.Form == FormS1 && RefID(sf.Value) == 0:
				lit, why := e.literal(sf.Value, fieldDesc(fd, fp.Field))
				if why != "" {
					e.demote(fp, why)
					continue
				}
				mf.Members[cp.Class] += fmt.Sprintf("%senum %s %s = %s;\n", visibility(fd), dtype, dname, lit)
				e.emitted[fp.Field] = true
			case fp.Form == FormS1:
				o := cs.Object(RefID(sf.Value))
				var elems []string
				for _, v := range o.Values {
					lit, why := e.literal(v, o.Array[1:])
					if why != "" {
						e.demote(fp, why)
						elems = nil
						break
					}
					elems = append(elems, lit)
				}
				if fp.Form == FormS1 {
					mf.Members[cp.Class] += fmt.Sprintf("%sstatic immutable %s %s = [%s];\n", visibility(fd),
						strings.TrimSuffix(dtype, "[]")+"[]", dname, strings.Join(elems, ", "))
					e.emitted[fp.Field] = true
				}
			case strings.HasPrefix(sf.Value, "r:") || strings.HasPrefix(sf.Value, "e:"):
				target := sf.Value[2:]
				owner, _, _ := SplitField(target)
				tn := e.names.Type(owner)
				on, _ := e.names.Field(target)
				if tn == "" || on == "" {
					e.demote(fp, "the compiled tree doesn't declare "+target)
					continue
				}
				e.importOf(owner)
				getter := fmt.Sprintf("%sstatic %s %s() @property nothrow @nogc\n{\n    return %s.%s;\n}\n",
					visibility(fd), dtype, dname, tn, on)
				mf.Members[cp.Class] += getter
				e.aliases = append(e.aliases, &alias{fp: fp, module: name, class: cp.Class, target: target, getter: getter})
			default:
				roots = append(roots, &s2root{cp: cp, fp: fp, cs: cs, value: sf.Value,
					slot: SlotName(ownerOf(e.names, cp.Class), dname)})
				mf.Members[cp.Class] += fmt.Sprintf("%sstatic %s %s() @property nothrow @nogc\n{\n    return snapshot_.%s;\n}\n",
					visibility(fd), dtype, dname, SlotName(ownerOf(e.names, cp.Class), dname))
			}
		}
	}
	// each root alone first: a root D can't hold is refused by itself, not with its module's others
	var ok []*s2root
	enums := map[*s2root][]string{}
	for _, rt := range roots {
		g := &graph{e: e}
		if _, why := g.value(rt.cs, rt.value, fieldDesc(e.r.Index.Fields[rt.fp.Field], rt.fp.Field)); why != "" {
			e.demote(rt.fp, why)
			mf.Members[rt.cp.Class] = dropGetter(mf.Members[rt.cp.Class], rt.slot)
			continue
		}
		enums[rt] = g.enums
		ok = append(ok, rt)
	}
	// CL78: a graph that names an enum constant of this module holds the constant's own object, so the constant must be
	// a root here too (a refused one is built elsewhere, at run time: another object)
	for changed := true; changed; {
		changed = false
		roots := map[string]bool{}
		for _, rt := range ok {
			roots[rt.fp.Field] = true
		}
		var kept []*s2root
		for _, rt := range ok {
			missing := ""
			for _, t := range enums[rt] {
				if !roots[t] && missing == "" {
					missing = t
				}
			}
			if missing != "" {
				e.demote(rt.fp, "it holds the enum constant "+missing+", which isn't static data")
				mf.Members[rt.cp.Class] = dropGetter(mf.Members[rt.cp.Class], rt.slot)
				changed = true
				continue
			}
			kept = append(kept, rt)
		}
		ok = kept
	}
	if len(ok) == 0 {
		return
	}
	holder, why := e.holder(ok)
	if why != "" {
		for _, rt := range ok {
			e.demote(rt.fp, why)
			mf.Members[rt.cp.Class] = dropGetter(mf.Members[rt.cp.Class], rt.slot)
		}
		return
	}
	mf.Holder = holder
	for _, rt := range ok {
		e.emitted[rt.fp.Field] = true
	}
	if !contains(mf.Imports, SnapshotTagModule+" : SnapshotTag") {
		mf.Imports = append(mf.Imports, SnapshotTagModule+" : SnapshotTag")
	}
}

// dropGetter removes a demoted root's getter.
func dropGetter(members, slot string) string {
	var keep []string
	for _, decl := range strings.SplitAfter(members, "}\n") {
		if !strings.Contains(decl, "snapshot_."+slot+";") {
			keep = append(keep, decl)
		}
	}
	return strings.Join(keep, "")
}

func (e *emitter) demote(fp *FieldPlan, why string) {
	fp.Form, fp.Reason = FormS3, "D form: "+why
}

// visibility is the D visibility word (with a space) for a Java field: private, protected, package, or none.
func visibility(fd *ir.Node) string {
	switch {
	case fd == nil, hasMod(fd, "public"):
		return ""
	case hasMod(fd, "private"):
		return "private "
	case hasMod(fd, "protected"):
		return "protected "
	}
	if t := fd; t != nil {
		return "package "
	}
	return ""
}

func fieldDesc(fd *ir.Node, sym string) string {
	if fd != nil {
		return ir.Erase(fd.Type, nil)
	}
	_, _, d := SplitField(sym)
	return d
}

// holder builds the module's holder: an inline expression when no object is shared and there's no cycle, else a
// CTFE function that names each object once.
func (e *emitter) holder(roots []*s2root) (string, string) {
	var b strings.Builder
	b.WriteString("// Build-time class initialization (S2): this module's static objects, built at compile time.\n")
	b.WriteString("private struct Snapshot_\n{\n")
	for _, rt := range roots {
		_, dtype := e.names.Field(rt.fp.Field)
		fmt.Fprintf(&b, "    %s %s;\n", dtype, rt.slot)
	}
	b.WriteString("}\n\n")
	g := &graph{e: e}
	var vals []string
	for _, rt := range roots {
		v, why := g.value(rt.cs, rt.value, fieldDesc(e.r.Index.Fields[rt.fp.Field], rt.fp.Field))
		if why != "" {
			return "", why
		}
		vals = append(vals, v)
	}
	if len(g.locals) == 0 {
		fmt.Fprintf(&b, "private Snapshot_ snapshot_ = Snapshot_(%s);\n", strings.Join(vals, ", "))
		return b.String(), ""
	}
	b.WriteString("private Snapshot_ snapshot_ = buildSnapshot_();\n\n")
	b.WriteString("private Snapshot_ buildSnapshot_() pure nothrow\n{\n")
	for _, l := range g.locals {
		fmt.Fprintf(&b, "    %s\n", l)
	}
	for _, p := range g.patches {
		lhs, target, _ := strings.Cut(p, "\x00")
		fmt.Fprintf(&b, "    %s = %s;\n", lhs, g.nameOf[target])
	}
	fmt.Fprintf(&b, "    return Snapshot_(%s);\n}\n", strings.Join(vals, ", "))
	return b.String(), ""
}

// graph spells a class snapshot's objects as D expressions.
type graph struct {
	e       *emitter
	locals  []string       // `auto oN = new C(..);` for shared or cyclic objects, in construction order
	patches []string       // back edges assigned after construction
	named   map[string]int // class+id -> 1 while building, 2 when named by a local
	nameOf  map[string]string
	target  map[string]bool // objects a back edge points at: they need a local
	enums   []string        // CL78: the enum constants (of this module) the graph names
}

func (g *graph) key(cs *ClassSnap, id int) string { return cs.Class + "#" + strconv.Itoa(id) }

// value is a D expression for a snapshot value of a descriptor.
func (g *graph) value(cs *ClassSnap, v, desc string) (string, string) {
	id := RefID(v)
	if id == 0 {
		if strings.HasPrefix(v, "e:") || strings.HasPrefix(v, "r:") {
			target := v[2:]
			owner, _, _ := SplitField(target)
			tn := g.e.names.Type(owner)
			fn, _ := g.e.names.Field(target)
			if tn == "" || fn == "" {
				return "", "the compiled tree doesn't declare " + target
			}
			if strings.HasPrefix(v, "r:") {
				return "", "an object of another class's snapshot inside a graph (G8: CTFE can't read another static)"
			}
			// CL78: an enum constant is its own class's snapshot object: one of this module's is named by its local,
			// another module's can't be read at compile time
			ts := g.e.r.Snapshot.Class(owner)
			var tf *SnapField
			if ts != nil {
				tf = ts.Field(target)
			}
			if g.e.moduleOf(owner) != g.e.current || tf == nil || RefID(tf.Value) == 0 {
				return "", "an enum constant of another module's snapshot inside a graph (G8: CTFE can't read another static)"
			}
			g.enums = append(g.enums, target)
			return g.value(ts, tf.Value, desc)
		}
		return g.e.literal(v, desc)
	}
	if g.named == nil {
		g.named, g.nameOf, g.target = map[string]int{}, map[string]string{}, map[string]bool{}
	}
	k := g.key(cs, id)
	switch g.named[k] {
	case 1:
		return "", "a cycle" // handled by the caller through a patch
	case 2:
		return g.nameOf[k], ""
	}
	o := cs.Object(id)
	if o == nil {
		return "", "a dangling object id"
	}
	if o.Array != "" {
		if o.Refs > 1 {
			return "", "an array two references share (G8: D duplicates array literals in static data)"
		}
		var elems []string
		for _, x := range o.Values {
			s, why := g.value(cs, x, o.Array[1:])
			if why != "" {
				return "", why
			}
			elems = append(elems, s)
		}
		if len(elems) == 0 {
			return "null", "" // a Java empty array: D's empty slice (length 0; identity isn't observable)
		}
		return "[" + strings.Join(elems, ", ") + "]", ""
	}
	tn := g.e.names.Type(o.Class)
	if tn == "" {
		return "", "the compiled tree doesn't declare " + strings.TrimPrefix(o.Class, "T:")
	}
	g.e.importOf(o.Class)
	if why := g.e.ctor(o.Class); why != "" {
		return "", why
	}
	g.named[k] = 1
	args := []string{"SnapshotTag.init"}
	var back []string
	for _, f := range o.Fields {
		_, _, fdesc := SplitField(f[0])
		if id := RefID(f[1]); id > 0 && g.named[g.key(cs, id)] == 1 {
			// a back edge of a cycle: null now, assigned once the target is named
			fname, _ := g.e.names.Field(f[0])
			owner, _, _ := SplitField(f[0])
			if fd := g.e.r.Index.Fields[f[0]]; fd != nil && hasMod(fd, "private") &&
				g.e.moduleOf(owner) != g.e.current {
				return "", "a cycle through a private field of another module"
			}
			back = append(back, fname+"\x00"+g.key(cs, id))
			g.target[g.key(cs, id)] = true
			args = append(args, "null")
			continue
		}
		if _, dt := g.e.names.Field(f[0]); len(fdesc) == 1 && dt != "" && dt != dPrims[fdesc[0]] {
			// the tree holds the primitive another way (an atomic's `shared ProcessWord`): no literal spells it
			return "", "the compiled tree holds " + f[0] + " as " + dt
		}
		s, why := g.value(cs, f[1], fdesc)
		if why != "" {
			return "", why
		}
		args = append(args, s)
	}
	expr := "new " + tn + "(" + strings.Join(args, ", ") + ")"
	enum := false
	if t := g.e.r.Index.Types[o.Class]; t != nil && t.Enum() {
		enum = true // CL78: one object however many graphs name the constant
	}
	if o.Refs <= 1 && len(back) == 0 && !g.target[k] && !enum {
		g.named[k] = 0
		return expr, ""
	}
	name := "o" + strconv.Itoa(len(g.locals)+1)
	g.locals = append(g.locals, "auto "+name+" = "+expr+";")
	g.named[k], g.nameOf[k] = 2, name
	for _, b := range back {
		field, target, _ := strings.Cut(b, "\x00")
		g.patches = append(g.patches, name+"."+field+"\x00"+target) // rendered once every object is named
	}
	return name, ""
}

// importOf makes the module being emitted import the top-level type that spells sym, when it is another module's.
func (e *emitter) importOf(sym string) {
	t := e.r.Index.Types[sym]
	for t != nil && t.Outer != nil {
		t = t.Outer
	}
	if t == nil {
		return
	}
	m := e.names.Module(t.Sym)
	if m == "" || m == e.current {
		return
	}
	imp := m + " : " + strings.SplitN(e.names.Type(t.Sym), ".", 2)[0]
	if mf := e.mod(e.current); !contains(mf.Imports, imp) {
		mf.Imports = append(mf.Imports, imp)
	}
}

func (e *emitter) moduleOf(sym string) string {
	t := e.r.Index.Types[sym]
	for t != nil && t.Outer != nil {
		t = t.Outer
	}
	if t == nil {
		return ""
	}
	return e.names.Module(t.Sym)
}

// ctor emits a class's snapshot constructor (and its superclasses') into the class's own module.
func (e *emitter) ctor(sym string) string {
	if e.ctors[sym] {
		return ""
	}
	t := e.r.Index.Types[sym]
	if t == nil {
		return "a class outside the corpus"
	}
	var params, assigns []string
	superArgs := []string{"SnapshotTag.init"}
	hasSuper := t.Super != "" && e.r.Index.Types[t.Super] != nil && !rootClasses[t.Super]
	superFields := []string(nil)
	if hasSuper {
		if why := e.ctor(t.Super); why != "" {
			return why
		}
		superFields = instanceFieldOrder(e.r.Index, t.Super)
	} else if t.Super == enumClass {
		hasSuper, superFields = true, enumFields // java.lang.Enum's snapshot constructor is its own module's
	}
	if hasSuper {
		for _, f := range superFields {
			name, _ := e.names.Field(f)
			superArgs = append(superArgs, "s_"+name)
			_, dtype := e.names.Field(f)
			params = append(params, dtype+" s_"+name)
		}
	}
	for _, f := range instanceFieldOrder(e.r.Index, sym) {
		owner, _, _ := SplitField(f)
		if owner != sym {
			continue
		}
		name, dtype := e.names.Field(f)
		if name == "" {
			return "the compiled tree doesn't declare " + f
		}
		params = append(params, dtype+" "+name)
		assigns = append(assigns, "this."+name+" = "+name+";")
	}
	var b strings.Builder
	fmt.Fprintf(&b, "package(flint) this()(SnapshotTag%s) pure nothrow @nogc\n{\n", prefixComma(params))
	if hasSuper {
		fmt.Fprintf(&b, "    super(%s);\n", strings.Join(superArgs, ", "))
	}
	for _, a := range assigns {
		fmt.Fprintf(&b, "    %s\n", a)
	}
	b.WriteString("}\n")
	m := e.mod(e.moduleOf(sym))
	m.Members[sym] += b.String()
	if !contains(m.Imports, SnapshotTagModule+" : SnapshotTag") {
		m.Imports = append(m.Imports, SnapshotTagModule+" : SnapshotTag")
	}
	e.ctors[sym] = true
	return ""
}

// rootClasses are the superclasses a snapshot constructor never calls: D supplies them (Object), or Record has no
// state. java.lang.Enum isn't one: an enum's own constant is an object of the snapshot (CL78), whose snapshot
// constructor sets Enum's name and ordinal.
var rootClasses = map[string]bool{"T:java.lang.Object": true, "T:java.lang.Record": true}

func prefixComma(list []string) string {
	if len(list) == 0 {
		return ""
	}
	return ", " + strings.Join(list, ", ")
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

// literal is a D literal for a primitive, String or null value of a descriptor.
func (e *emitter) literal(v, desc string) (string, string) {
	if v == "null" {
		return "null", ""
	}
	if units, ok := ir.StringUnits(v); ok {
		return dString(units), ""
	}
	switch desc {
	case "Z":
		return v, ""
	case "B", "S":
		return "cast(" + dPrims[desc[0]] + ") " + v, ""
	case "C":
		return "cast(wchar) " + v, ""
	case "I":
		if v == "-2147483648" {
			return "int.min", ""
		}
		return v, ""
	case "J":
		if v == "-9223372036854775808" {
			return "long.min", ""
		}
		return v + "L", ""
	case "F", "D":
		if !canonicalFloat(v) {
			return "", "a NaN with a payload (G8: D CTFE quiets signalling NaNs)"
		}
		return floatLiteral(v), ""
	}
	return "", "a value " + v + " of " + desc
}

// floatLiteral spells a float or double bit pattern exactly: a hexadecimal literal, or nan and the infinities.
func floatLiteral(v string) string {
	n, _ := strconv.ParseInt(v[2:], 10, 64)
	isFloat := v[0] == 'f'
	var d float64
	ty, suffix := "double", ""
	if isFloat {
		d = float64(math.Float32frombits(uint32(int32(n))))
		ty, suffix = "float", "f"
	} else {
		d = math.Float64frombits(uint64(n))
	}
	switch {
	case math.IsNaN(d):
		return ty + ".nan"
	case math.IsInf(d, 1):
		return ty + ".infinity"
	case math.IsInf(d, -1):
		return "-" + ty + ".infinity"
	case d == 0 && math.Signbit(d):
		return "-0.0" + suffix
	case d == 0:
		return "0.0" + suffix
	}
	return strconv.FormatFloat(d, 'x', -1, 64) + suffix
}

// dString is a D string literal of UTF-16 units: UTF-8, escaped, with R14's U+FFFD for a lone surrogate.
func dString(units []uint16) string {
	var b strings.Builder
	b.WriteByte('"')
	for _, r := range utf16x.Decode(units) {
		switch {
		case r == '"' || r == '\\':
			b.WriteByte('\\')
			b.WriteRune(r)
		case r < 0x20 || r == 0x7f:
			fmt.Fprintf(&b, "\\x%02x", r)
		case r == 0x2028 || r == 0x2029:
			fmt.Fprintf(&b, "\\u%04x", r)
		default:
			b.WriteRune(r)
		}
	}
	b.WriteByte('"')
	return b.String()
}

// SlotName is an S2 root's member of the module's holder struct: the class's D spelling and the field's D name. A
// member type's spelling is dotted (FdLibm.RemPio2), which no D identifier holds, so its dots become underscores.
func SlotName(typeSpelling, field string) string {
	return strings.ReplaceAll(typeSpelling, ".", "_") + "_" + field
}
