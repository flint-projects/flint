// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"crypto/sha256"
	"encoding/hex"
	"sort"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/tables"
)

// The declaration passes, B3 of ADR-037 Phase B (compiler-ir.md 2.1 and 2.2, as built in 1.10):
//
//   - select (L2): each type's D kind from its Java kind and its port plan (R3's D-3, R25's final class, the plan
//     kinds), and the type refusals (a Java enum, record or annotation, a plan kind that doesn't fit, templated
//     storage);
//   - place (L3): each unit's D module and each declaration's D name (R1's row or prediction, jdk-port.md rule 1's
//     leaves, R19, R24's `name_`, a field named like a method);
//   - types (L4): the D spelling of every field, parameter and result type (dtype.go);
//   - members (L5): the declaration shapes: visibility, static, override, abstract and final; R3, R7's refusal, R8's
//     Throwable constructors, R11's heads, R24's accessors, R26's base signatures, R27's member templates and erased
//     storage, the plan's method and accessor attributes, the port:hand block (its members shadow Java's), overload
//     aliases, `volatile` fields on flint:conc's ProcessWord and ProcessSlot (coordinator decision 4), and the
//     pending members (I7) with the porter's reasons;
//   - constants (L6): B33's constant initializers from javac's constant values, through the body passes'
//     expression lowering (so they print as the translator prints them), and literal field initializers.
//
// They write stage L's declaration fields; the bodies stay in stage J for the body passes, which read the facts
// through DeclFacts (declfacts.go).

// The pass names.
const (
	SelectName    = "select"
	PlaceName     = "place"
	TypesName     = "types"
	MembersName   = "members"
	ConstantsName = "constants"
)

// The declaration passes.
var (
	SelectPass = &Pass{Name: SelectName, Version: 1, Stage: StageJ, Needs: []string{"world"}, Gives: []string{"kinds"},
		After: []string{WorldName}, Run: func(s *State) error { s.declarer().selectAll(); return nil }}
	PlacePass = &Pass{Name: PlaceName, Version: 1, Stage: StageJ, Needs: []string{"kinds"}, Gives: []string{"names"},
		After: []string{SelectName}, Run: func(s *State) error { s.declarer().placeAll(); return nil }}
	TypesPass = &Pass{Name: TypesName, Version: 1, Stage: StageJ, Needs: []string{"names"}, Gives: []string{"dtypes"},
		After: []string{PlaceName}, Run: func(s *State) error { s.declarer().typesAll(); return nil }}
	MembersPass = &Pass{Name: MembersName, Version: 1, Stage: StageJL, Needs: []string{"dtypes"},
		Gives: []string{"members"}, After: []string{TypesName},
		Run: func(s *State) error { s.declarer().membersAll(); return nil }}
	ConstantsPass = &Pass{Name: ConstantsName, Version: 1, Stage: StageJL, Needs: []string{"members"},
		Gives: []string{"decls"}, After: []string{MembersName},
		Run: func(s *State) error { s.declarer().constantsAll(); return nil }}
)

// Storage values of a lowered Field (stage L's `storage`, compiler-ir.md 1.2).
const (
	StoragePlain    = "plain"    // a D field
	StorageAccessor = "accessor" // R24: a private `name_` behind a final accessor
	StorageConstant = "constant" // B33: a manifest constant (D enum)
	StorageAtomic   = "atomic"   // decision 4: a volatile field on flint:conc's ProcessWord or ProcessSlot
	// StorageLazy is B45's static final with a non-constant initializer: a ProcessSlot published once by a getter
	StorageLazy = "lazy"
	// StorageHandle is R29's static final VarHandle or Unsafe handle: no declaration and no row (B47 lowers the calls
	// on it to its field's flint:conc storage)
	StorageHandle = "handle"
	// StorageRuntime is CL75's static of a class initialized at run time (JLS 12.4): a field of the class's one
	// statics object, read and written through a `ref` accessor of the field's name that runs the class's initializer
	// once, at its first use
	StorageRuntime = "runtime"
)

// ErasedFact marks a field of a generic class whose Java type is one of the class's type variables (CL97, the
// coordinator's decision on templated storage, round 11): under the whole-library compile it is declared at the
// variable's erasure, as javac erases it (Object_, or its bound's class), not as D template storage. The fact's value
// is the erasure's signature; a read is a checked cast back to the variable's instance (the runtime's javaCast, a
// static upcast for the erased instance) and a write converts the value to the erasure (CL55's root-class
// conversion).
const ErasedFact = "compile-library.erased"

// ClassInitFact marks the whole-library compile's class initializer (CL75): the class's static field initializers and
// static blocks, in source order, as one static method; it may write the class's final statics.
const ClassInitFact = "compile-library.clinit"

// DeclReport is what the declaration passes decided beyond the corpus: the refused types, by type ID, with the
// porter's reason.
type DeclReport struct {
	Refused map[string]string
}

// declarer holds the declaration passes' state across the five passes.
type declarer struct {
	st     *State
	in     DeclInputs
	report *DeclReport
	types  []*declType            // every declared type, outer types first
	byNode map[*Node]*declType    // Type node -> its state
	errs   map[*Node]*declRefusal // a declaration's type that doesn't spell (types), its first refusal
	rules  map[*Node]map[string]bool
	// spelled are the rules each declaration's type spellings applied (types); members takes them into the row when
	// it keeps the spellings (R11's heads don't)
	spelled map[*Node]map[string]bool
	byID    map[string]*declType       // type ID -> its state
	world   map[string]*Symbol         // world symbols by symbol, once DeclFacts asks
	below   map[string]map[string]bool // CL95: the instance methods of each type's subtypes, by D name
}

// declType is one Java type's declaration state.
type declType struct {
	unit      *Unit
	node      *Node
	outer     *declType
	id        string // canonical type ID
	info      *TypeInfo
	plan      *PlanInfo
	iface     bool // a D interface (an interface ported as an abstract class is not, R3's D-3)
	javaIfc   bool // a Java interface
	final     bool // Java's final class
	refused   string
	sp        *spelling
	names     map[string]string // Java field name -> D field name
	facts     *BaseFacts
	hand      *HandInfo
	handNames map[string]bool
	throwable bool
	overloads [][]string // the D base constructors R8 forwards to (nil: unknown)
	// elementParam and elementMethods: a one-parameter generic type's parameter and the bases it instantiates with
	// it (elementBaseMethods, R27's element signatures).
	elementParam   string
	elementMethods map[string][]DSig
	computed       bool // a field initializer or initializer block runs in a constructor
}

func (s *State) declarer() *declarer {
	if s.declState == nil {
		in := s.Inputs
		if in == nil {
			in = noInputs{}
		}
		s.declState = &declarer{st: s, in: in, report: &DeclReport{Refused: map[string]string{}},
			byNode: map[*Node]*declType{}, errs: map[*Node]*declRefusal{}, rules: map[*Node]map[string]bool{},
			spelled: map[*Node]map[string]bool{},
			byID:    map[string]*declType{}}
		s.Declared = s.declState.report
	}
	return s.declState
}

// typeID is a Type node's canonical ID.
func typeID(t *Node) string { return canonicalOf(strings.TrimPrefix(t.Sym, "T:")) }

// ruleSet is a declaration's rule set, created on first use.
func (d *declarer) ruleSet(n *Node) map[string]bool {
	r := d.rules[n]
	if r == nil {
		r = map[string]bool{}
		d.rules[n] = r
	}
	return r
}

// spelledSet is the set of rules a declaration's type spellings applied.
func (d *declarer) spelledSet(n *Node) map[string]bool {
	r := d.spelled[n]
	if r == nil {
		r = map[string]bool{}
		d.spelled[n] = r
	}
	return r
}

// takeSpelled adds a declaration's spelling rules to its row's.
func (d *declarer) takeSpelled(n *Node) {
	set := d.ruleSet(n)
	for r := range d.spelled[n] {
		set[r] = true
	}
}

// ---- select (L2) ----

func (d *declarer) selectAll() {
	for _, u := range d.st.Corpus.Units {
		for _, t := range u.Decls {
			if t.K == "Type" {
				d.selectType(u, t, nil)
			}
		}
	}
}

func (d *declarer) selectType(u *Unit, t *Node, outer *declType) {
	dt := &declType{unit: u, node: t, outer: outer, id: typeID(t)}
	d.types = append(d.types, dt)
	d.byNode[t] = dt
	d.byID[dt.id] = dt
	dt.info = d.in.Type(dt.id)
	if dt.info != nil {
		dt.plan = dt.info.Plan
	}
	dt.javaIfc = t.JavaKind == "interface"
	dt.iface = dt.javaIfc
	dt.final = contains(t.Mods, "final")
	refuse := func(format string, args ...any) { dt.refused = refuseDecl(format, args...).msg }
	switch {
	case dt.plan == nil:
		refuse("the type has no port plan entry")
	case t.JavaKind != "class" && t.JavaKind != "interface":
		refuse("a Java %s", t.JavaKind)
	case dt.javaIfc && dt.plan.Kind != "interface" && dt.plan.Kind != "abstract class":
		refuse("plan kind %s for a Java %s", kindText(dt.plan.Kind), t.JavaKind)
	case !dt.javaIfc && dt.plan.Kind != "class" && dt.plan.Kind != "final class" && dt.plan.Kind != "abstract class":
		refuse("plan kind %s for a Java %s", kindText(dt.plan.Kind), t.JavaKind)
	case dt.javaIfc && dt.plan.Kind == "abstract class" && len(d.javaInterfaces(dt)) > 0:
		refuse("an interface ported as an abstract class (D-3) that extends interfaces")
	case dt.plan.Storage != "" && dt.plan.Storage != "erased":
		refuse("templated storage")
	case dt.unknownAnnotation(d.in.Source(dt.id)) != "":
		refuse("%s", dt.unknownAnnotation(d.in.Source(dt.id)))
	}
	if dt.plan != nil && dt.javaIfc && dt.plan.Kind == "abstract class" {
		dt.iface = false // R3's D-3: an interface implemented selectively is an abstract class
	}
	if dt.refused != "" {
		d.report.Refused[dt.id] = dt.refused
	} else {
		t.DKind = "class"
		if dt.iface {
			t.DKind = "interface"
		}
		t.By = SelectName
		if on, ok := dt.plan.Optimize[O4Name]; ok && len(t.TypeParams) > 0 {
			setFact(t, O4Name, map[bool]string{true: O4PlanOn, false: O4PlanOff}[on]) // the plan's O4 choice
		}
	}
	for _, m := range t.Members {
		if m.K == "Type" && m.Nesting != "local" && m.Nesting != "anonymous" {
			d.selectType(u, m, dt)
		}
	}
}

func kindText(k string) string {
	if k == "" {
		return "None"
	}
	return k
}

// unknownAnnotation is CheckAnnotations' refusal of a declaration's annotations, or "".
func (dt *declType) unknownAnnotation(src *SourceInfo) string {
	if src == nil || src.Unknown == "" {
		return ""
	}
	return src.Unknown
}

// javaInterfaces are a type's Java interfaces (or the plan's D design, P4), without the marker interfaces: canonical
// IDs, or the plan's written names.
func (d *declarer) javaInterfaces(dt *declType) []string {
	var out []string
	for _, i := range dt.node.Interfaces {
		t, err := parseSig(i)
		if err != nil || t.kind != 'L' {
			out = append(out, i)
			continue
		}
		if tables.DroppedBase(canonicalOf(t.name)) && !Library(d.in) {
			continue // the whole-library compile declares Serializable and Cloneable, and keeps them as bases
		}
		if Library(d.in) && tables.Type(canonicalOf(t.name)) == nil {
			// CL51: an interface the compiled library doesn't declare (java.lang.constant.Constable, a refused one)
			// leaves the D base list; the class keeps every other supertype
			if info := d.in.Type(canonicalOf(t.name)); info == nil || info.D == "" {
				continue
			}
		}
		out = append(out, i)
	}
	return out
}

// ---- place (L3) ----

func (d *declarer) placeAll() {
	for _, dt := range d.types {
		if dt.refused != "" {
			continue
		}
		t := dt.node
		t.DName = body.DName(lastOf(dt.id))
		if Library(d.in) && dt.outer == nil && dt.info != nil && dt.info.D != "" {
			t.DName = lastOf(dt.info.D) // the whole-library compile names druntime's reserved classes (Error_)
		}
		if dt.outer != nil && len(dt.outer.node.TypeParams) > 0 {
			// R13: a generic type's nested type is hoisted beside it as <Outer><Name>
			t.DName = dt.outer.node.DName + t.DName
		}
		if dt.outer == nil {
			if dt.info != nil && dt.info.D != "" {
				dt.unit.DModule = headOf(dt.info.D)
			}
			dt.unit.Leaf = dt.info != nil && dt.info.JDK
		}
		dt.names = map[string]string{}
		methods := map[string]bool{}
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "method" && m.Origin != "mandated" {
				methods[body.DName(m.Name)] = true
			}
		}
		if Library(d.in) {
			// CL95: a supertype's function of the name is hidden by a D field too (ByteBuffer's isReadOnly field beside
			// Buffer's isReadOnly()): the field takes the `_`
			d.inheritedMethods(dt, methods, map[string]bool{})
		}
		var below map[string]bool
		if Library(d.in) {
			below = d.subtypeMethods()[dt.id]
		}
		for _, m := range t.Members {
			switch m.K {
			case "Field":
				name := body.DName(m.Name)
				if methods[name] || Library(d.in) && dAlias[name] ||
					below[name] && !contains(m.Mods, "private") && !dt.javaIfc {
					name += "_"
				}
				dt.names[m.Name] = name
				if !dt.iface && !contains(m.Mods, "static") && contains(m.Mods, "final") &&
					(contains(m.Mods, "public") || contains(m.Mods, "protected")) {
					dt.names[m.Name] = body.DName(m.Name) + "_" // R24: the private field behind the accessor
				}
				m.DName = dt.names[m.Name]
			case "Method":
				if m.Role == "method" {
					m.DName = body.DName(m.Name)
				}
				for _, p := range m.Params {
					p.DName = body.DName(p.Name)
					if Library(d.in) && dAlias[p.DName] {
						p.DName += "_"
					}
				}
			case "EnumConstant":
				m.DName = body.DName(m.Name)
			}
		}
	}
}

// ---- types (L4) ----

func (d *declarer) typesAll() {
	for _, dt := range d.types {
		if dt.refused != "" {
			continue
		}
		t := dt.node
		params, outer := map[string]bool{}, map[string]bool{}
		for _, tp := range t.TypeParams {
			params[tp.Name] = true
		}
		for o := dt.outer; o != nil; o = o.outer {
			for _, tp := range o.node.TypeParams {
				outer[tp.Name] = true
			}
		}
		selfD := ""
		if dt.info != nil {
			selfD = dt.info.D
		}
		dt.sp = &spelling{in: d.in, pkg: d.packageOf(dt), params: params, outer: outer, self: dt.id, selfD: selfD,
			rules: map[string]bool{}, imports: map[string]string{}}
		for _, m := range t.Members {
			switch m.K {
			case "Field":
				src := d.in.Source(m.Element)
				sig := m.Type
				if erasure := d.erasedField(dt, m); erasure != "" {
					sig = erasure // CL97: the field's storage is its type variable's erasure, as Java's
				}
				d.spellInto(dt, m, sig, &m.DType, src != nil && src.Nullable, nil)
			case "Method":
				if m.Origin == "mandated" {
					continue
				}
				sp := dt.sp
				if len(m.TypeParams) > 0 { // R27: a member template's parameters spell by name
					sp = dt.withParams(m)
				}
				src := d.in.Source(m.Element)
				if m.Role == "method" {
					d.spellInto(dt, m, m.Returns, &m.DType, src != nil && src.Nullable, sp)
				}
				for i, p := range m.Params {
					nullable := false
					if src != nil && i < len(src.Params) {
						nullable = src.Params[i].Nullable
					}
					if p.Varargs && !arrayVarargs(p.Type) {
						continue // R7: refused by members
					}
					var into string
					d.spellParam(dt, m, p, nullable, sp, &into)
					p.DType = into
				}
			}
		}
	}
}

// packageOf is a type's Java package (its unit's).
func (d *declarer) packageOf(dt *declType) string {
	for o := dt; o != nil; o = o.outer {
		if o.outer == nil {
			return o.unit.Package
		}
	}
	return ""
}

// withParams is the type's spelling with a member template's type parameters known.
func (dt *declType) withParams(m *Node) *spelling {
	sp := *dt.sp
	sp.params = map[string]bool{}
	for k := range dt.sp.params {
		sp.params[k] = true
	}
	for _, tp := range m.TypeParams {
		sp.params[tp.Name] = true
	}
	return &sp
}

// spellInto spells a declaration's type into *into, recording its rules on the declaration, or its refusal.
func (d *declarer) spellInto(dt *declType, decl *Node, sig string, into *string, nullable bool, sp *spelling) {
	if sig == "" || sig == "V" {
		if decl.K == "Method" {
			*into = "void"
		}
		return
	}
	if sp == nil {
		sp = dt.sp
	}
	rules := sp.rules
	sp.rules = d.spelledSet(decl)
	spelled, err := sp.typeD(sig, nullable, false, true)
	sp.rules = rules
	if err != nil {
		if d.errs[decl] == nil {
			d.errs[decl] = err.(*declRefusal)
		}
		return
	}
	*into = spelled
}

func (d *declarer) spellParam(dt *declType, m, p *Node, nullable bool, sp *spelling, into *string) {
	if sp == nil {
		sp = dt.sp
	}
	rules := sp.rules
	sp.rules = d.spelledSet(m)
	spelled, err := sp.typeD(p.Type, nullable, false, true)
	sp.rules = rules
	if err != nil {
		if d.errs[p] == nil {
			d.errs[p] = err.(*declRefusal)
		}
		return
	}
	*into = spelled
}

// ---- shared ----

// visibilityOf is a member's Java visibility (an interface's members are public).
func visibilityOf(mods []string, iface bool) string {
	for _, v := range []string{"public", "protected", "private"} {
		if contains(mods, v) {
			return v
		}
	}
	if iface {
		return "public"
	}
	return "package"
}

// sortedRules orders R rule IDs by number, as a row lists them.
func sortedRules(set map[string]bool) []string {
	out := make([]string, 0, len(set))
	for k := range set {
		out = append(out, k)
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := ruleNumber(out[i]), ruleNumber(out[j])
		if a != b {
			return a < b
		}
		return out[i] < out[j]
	})
	return out
}

func ruleNumber(id string) int {
	n := 0
	for _, c := range id[1:] {
		if c < '0' || c > '9' {
			break
		}
		n = n*10 + int(c-'0')
	}
	return n
}

// digestText is a text's sha256, hex.
func digestText(text string) string {
	sum := sha256.Sum256([]byte(text))
	return hex.EncodeToString(sum[:])
}

// dAlias are druntime's and the rulebook's type names a Java identifier may spell (`String string;`): the
// whole-library compile gives such a field or parameter R19's underscore, as a keyword gets.
var dAlias = map[string]bool{"string": true, "wstring": true, "dstring": true, "size_t": true, "ptrdiff_t": true,
	"Any": true, "Nullable": true, "noreturn": true, "hash_t": true, "equals_t": true}

// inheritedMethods adds the D names of the methods of a declared type's supertypes in the batch (CL95).
func (d *declarer) inheritedMethods(dt *declType, into map[string]bool, seen map[string]bool) {
	for _, sig := range append([]string{dt.node.Super}, dt.node.Interfaces...) {
		id := strings.TrimSuffix(strings.TrimPrefix(Erase(sig, nil), "L"), ";")
		id = canonicalOf(strings.ReplaceAll(id, "/", "."))
		st := d.byID[id]
		if sig == "" || st == nil || seen[id] {
			continue
		}
		seen[id] = true
		for _, m := range st.node.Members {
			if m.K == "Method" && m.Role == "method" && m.Origin != "mandated" && !contains(m.Mods, "static") {
				into[body.DName(m.Name)] = true
			}
		}
		d.inheritedMethods(st, into, seen)
	}
}

// subtypeMethods are, per declared type, the D names of the instance methods its subtypes in the batch declare
// (CL95, the other way): a subclass's function hides an inherited field of its name in D, where Java keeps the two
// apart (ConcurrentHashMap.KeyIterator#next() beside Traverser's `next` field, which CL97 declares), so such a
// non-private field takes the `_` too.
func (d *declarer) subtypeMethods() map[string]map[string]bool {
	if d.below != nil {
		return d.below
	}
	d.below = map[string]map[string]bool{}
	for _, dt := range d.types {
		var names []string
		for _, m := range dt.node.Members {
			if m.K == "Method" && m.Role == "method" && m.Origin != "mandated" && !contains(m.Mods, "static") {
				names = append(names, body.DName(m.Name))
			}
		}
		if len(names) == 0 {
			continue
		}
		seen := map[string]bool{}
		var up func(t *declType)
		up = func(t *declType) {
			for _, sig := range append([]string{t.node.Super}, t.node.Interfaces...) {
				id := strings.TrimSuffix(strings.TrimPrefix(Erase(sig, nil), "L"), ";")
				id = canonicalOf(strings.ReplaceAll(id, "/", "."))
				st := d.byID[id]
				if sig == "" || st == nil || seen[id] {
					continue
				}
				seen[id] = true
				if d.below[id] == nil {
					d.below[id] = map[string]bool{}
				}
				for _, n := range names {
					d.below[id][n] = true
				}
				up(st)
			}
		}
		up(dt)
	}
	return d.below
}

// erasedField is CL97: the erasure signature of an instance field whose Java type is one of its class's own type
// variables, in the whole-library compile ("" otherwise). The field is marked with ErasedFact. A variable whose
// bound erases to a generic class (`T extends Comparable<? super T>`: a raw type D can't spell), a volatile field
// (flint:conc's slot is typed) and an R24 accessor's storage (its accessor returns the variable) keep the refusal.
func (d *declarer) erasedField(dt *declType, f *Node) string {
	if !Library(d.in) || dt.javaIfc || contains(f.Mods, "static") || contains(f.Mods, "volatile") ||
		!strings.HasPrefix(f.Type, "T") || !strings.HasSuffix(f.Type, ";") {
		return ""
	}
	name := f.Type[1 : len(f.Type)-1]
	if !dt.sp.params[name] {
		return ""
	}
	if (contains(f.Mods, "public") || contains(f.Mods, "protected")) && contains(f.Mods, "final") {
		return ""
	}
	erasure := typeVarErasure(dt.node.TypeParams, name, 0)
	if erasure == "" {
		return ""
	}
	if f.Facts == nil {
		f.Facts = map[string]string{}
	}
	f.Facts[ErasedFact] = erasure
	return erasure
}

// typeVarErasure is a type variable's erasure (JLS 4.6): its first bound's, Object without one; "" when that is a
// parameterized class (a raw type in D) or no variable of the list has the name.
func typeVarErasure(params []*Node, name string, depth int) string {
	for _, tp := range params {
		if tp.Name != name {
			continue
		}
		if len(tp.Bounds) == 0 {
			return sigObject
		}
		b := tp.Bounds[0]
		switch {
		case strings.HasPrefix(b, "T") && strings.HasSuffix(b, ";") && depth < 8:
			return typeVarErasure(params, b[1:len(b)-1], depth+1)
		case strings.HasPrefix(b, "L") && strings.HasSuffix(b, ";") && !strings.Contains(b, "<"):
			return b
		}
		return ""
	}
	return ""
}
