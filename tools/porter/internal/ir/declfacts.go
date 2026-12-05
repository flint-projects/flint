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
	d     *declarer
	calls Calls // B5's call facts the declarations don't give yet (nil: refused)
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
		dt, m := f.fieldDecl(sym)
		if m != nil && m.K == "Field" && m.Storage == StorageHandle {
			return &FieldFact{Handle: HandleOf(m), Final: true, Static: true}, nil // R29: no declaration
		}
		batchStatic := dt != nil && m != nil && (contains(m.Mods, "static") || dt.javaIfc)
		if bridge, ok := f.calls.(interface {
			Field(*Node, string) (*FieldFact, *Refusal)
		}); ok && f.calls != nil {
			// another type's field as the translator's environment spells it; what it can't, the IR may declare
			fact, why := bridge.Field(owner, sym)
			if why == nil || !batchStatic {
				return fact, why
			}
		}
		if batchStatic {
			return f.otherStatic(dt, m, name, typeID(owner))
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
	fact := &FieldFact{Any: m.Type == sigObject && !Library(f.d.in)}
	switch {
	case m.Storage == "skipped":
		return nil, &Refusal{Form: "serialVersionUID", Slice: "facts"}
	case m.Storage == StorageHandle:
		return &FieldFact{Handle: HandleOf(m), Final: true, Static: true}, nil // R29: no declaration
	case m.Storage == StorageAtomic && !isPrim(m.Type) && !AtomicSlots &&
		!(Library(f.d.in) && !contains(m.Mods, "public") && !contains(m.Mods, "protected")):
		// coordinator decision 4: a reference's ProcessSlot waits for the cap decision (AtomicSlots); the
		// whole-library compile's sizes are information only, so a private one lands there (a protected one waits:
		// a subclass's reads would need B46 on the inherited path)
		return nil, Defer("B4", "", "volatile field", "%s is %s (decision 4)", name, m.DType)
	case m.Storage == StorageAtomic:
		// coordinator decision 4: calls lowers its reads and writes to ProcessWord/ProcessSlot operations (B46)
		fact.DName, fact.Final, fact.Atomic = dt.names[name], contains(m.Mods, "final"), "slot"
		if isPrim(m.Type) {
			fact.Atomic = "word"
		}
	case m.Storage == StorageRuntime:
		// CL75: the accessor's name; a non-final one is assignable anywhere in Java, a final one in the initializer
		fact.DName, fact.Static, fact.Runtime = dt.dname(name), true, true
		fact.Final = contains(m.Mods, "final")
	case static:
		fact.DName, fact.Final, fact.Static = dt.dname(name), true, true
	default:
		fact.DName, fact.Final = dt.names[name], contains(m.Mods, "final")
		fact.Erased = m.Facts[ErasedFact]
	}
	return fact, nil
}

// FieldDName is a field's D name as its readers spell it (dname), for the whole-library compile's own declarations
// of a field the declaration pass left pending (CL75's run-time statics).
func (f *DeclFacts) FieldDName(owner *Node, name string) string {
	if dt := f.d.byID[typeID(owner)]; dt != nil {
		return dt.dname(name)
	}
	return body.DName(name)
}

// dname is a field's D name as its declaration spells it: the declaration pass's (a `_` when the type declares a
// function of the name, Pattern.accept beside Pattern#accept(int, String)), else the Java name's.
func (dt *declType) dname(name string) string {
	if d := dt.names[name]; d != "" {
		return d
	}
	return body.DName(name)
}

// otherStatic is a static field of another type of the batch, spelled through that type.
func (f *DeclFacts) otherStatic(dt *declType, m *Node, name, self string) (*FieldFact, *Refusal) {
	if m.K == "Refused" {
		return nil, &Refusal{Form: "unmapped callee", Detail: m.Element, Slice: "facts"}
	}
	runtime := m.Storage == StorageRuntime
	if !dt.javaIfc && !contains(m.Mods, "final") && !runtime {
		return nil, &Refusal{Form: "mutable static of another type", Detail: dt.id + "." + name, Slice: "facts"}
	}
	if dt.info == nil || dt.info.D == "" {
		return nil, &Refusal{Form: "unmapped callee", Detail: m.Element, Slice: "facts"}
	}
	if Library(f.d.in) && len(dt.node.TypeParams) > 0 {
		// D gives each instance of a template its own statics: Java's one static is named only inside the type
		return nil, &Refusal{Form: "static of a generic type outside it", Detail: m.Element, Slice: "B7", Rule: "R27"}
	}
	fact := &FieldFact{Callee: f.spellMember(dt.id, dt.info.D+"."+dt.dname(name)), Final: true, Static: true}
	if runtime { // CL75: through the other class's accessor, which initializes it
		fact.Runtime, fact.Final = true, contains(m.Mods, "final")
	}
	if Library(f.d.in) { // the whole-library compile imports the type the static is spelled through
		sp := &spelling{in: f.d.in, self: self, imports: map[string]string{}}
		spelled, n, symbol := sp.nestedRef(dt.id, dt.info.D)
		fact.Callee = sp.bind(spelled, n, symbol) + "." + dt.dname(name)
		for k, v := range sp.imports {
			fact.Imports = append(fact.Imports, k+"="+v)
		}
	}
	return fact, nil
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

// TypeD spells a local's type as the body translator does: Object locals are refused (R23's Any waits for AnyOf). A
// type variable or a generic type (B43, R27) spells as the declarations do: the template's own type parameter, or a
// mapped generic type's template instance; the type's parameters and the member template's are in scope.
func (f *DeclFacts) TypeD(owner, member *Node, sig string) (string, []string, *Refusal) {
	if sig == sigObject && !Library(f.d.in) {
		return "", nil, &Refusal{Form: "Object local", Detail: "R23 Any", Slice: "facts"}
	}
	dt := f.d.byID[typeID(owner)]
	sp := &spelling{in: f.d.in, params: map[string]bool{}, outer: map[string]bool{}, rules: map[string]bool{},
		imports: map[string]string{}}
	if dt != nil && dt.sp != nil {
		sp.pkg, sp.self, sp.selfD = dt.sp.pkg, dt.sp.self, dt.sp.selfD
		for k := range dt.sp.params {
			sp.params[k] = true
		}
		for k := range dt.sp.outer {
			sp.outer[k] = true
		}
	}
	generic := genericSig(sig)
	if generic && member != nil {
		for _, tp := range member.TypeParams {
			sp.params[tp.Name] = true
		}
	}
	if boxed, ok := boxedD(sig); ok && !Library(f.d.in) {
		return boxed, []string{"Nullable=std.typecons.Nullable"}, nil
	}
	spelled, err := sp.typeD(sig, false, false, true)
	if err != nil {
		variable := strings.HasPrefix(strings.TrimLeft(sig, "["), "T")
		if variable || generic && genericRefusal(err.Error()) {
			form := "generic type"
			if variable {
				form = "type variable"
			}
			return "", nil, &Refusal{Form: form, Detail: err.Error(), Slice: "B7", Rule: "R27"}
		}
		return "", nil, &Refusal{Form: "unmapped type", Detail: err.Error(), Slice: "facts"}
	}
	var imports []string
	for name, symbol := range sp.imports {
		imports = append(imports, name+"="+symbol)
	}
	return spelled, imports, nil
}

// genericSig reports whether a signature names a type variable or a parameterized type (R27's forms).
func genericSig(sig string) bool {
	for strings.HasPrefix(sig, "[") {
		sig = sig[1:]
	}
	return strings.HasPrefix(sig, "T") || strings.Contains(sig, "<")
}

// genericRefusal reports whether a spelling refusal is R27's own (a raw use, a template's arity, a wildcard, an
// enclosing type's type variable), not a mapping fact.
func genericRefusal(why string) bool {
	for _, w := range []string{"type variable", "generic", "wildcard", "not a D template", "template arguments"} {
		if strings.Contains(why, w) {
			return true
		}
	}
	return false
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

// ---- B5's call facts ----

// Calls are the facts of calls the declaration passes don't give yet (another type's methods and constructors, engine
// bindings, R8's delegation arguments, a supertype's fields): the porter's bridge supplies them from the translator's
// environment. Without them those forms are refused as B3's.
type Calls interface {
	Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal)
	Delegation(owner *Node, sym string, self bool, n int) (*CalleeFact, *Refusal)
	Inherited(owner *Node, sym string) (*FieldFact, *Refusal)
}

// OtherField is CL86's: an instance field of another compiled class's object, as the whole-library compile's call
// facts declare it (refused without them).
func (f *DeclFacts) OtherField(owner *Node, sym string) (*FieldFact, *Refusal) {
	if o, ok := f.calls.(interface {
		OtherField(*Node, string) (*FieldFact, *Refusal)
	}); ok && f.calls != nil {
		return o.OtherField(owner, sym)
	}
	return nil, &Refusal{Form: "field of a reference", Detail: symName(sym), Slice: "B3", Rule: "B22"}
}

// WithCalls are these facts with another source's call facts.
func (f *DeclFacts) WithCalls(c Calls) *DeclFacts { return &DeclFacts{d: f.d, calls: c} }

// ownMethod is a method or constructor of a declared type of the batch by symbol: its type, and its Method (or its
// pending Refused) node.
func (f *DeclFacts) ownMethod(sym string) (*declType, *Node) {
	dt := f.d.byID[canonicalOf(symOwner(sym))]
	if dt == nil || dt.node.DKind == "" {
		return dt, nil
	}
	for _, m := range dt.node.Members {
		if (m.K == "Method" || m.K == "Refused") && m.Sym == sym {
			return dt, m
		}
	}
	return dt, nil
}

// Callee is a call's target. A member of the calling class is the IR's own declaration: pending when the IR leaves it
// pending, declared (with its D name and the plan's attributes) when the IR declares it, whatever the translator did
// with its body. Everything else comes from the call facts.
func (f *DeclFacts) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	var bridged *CalleeFact
	var why *Refusal
	if f.calls != nil {
		bridged, why = f.calls.Callee(owner, sym, recv)
	} else {
		why = Defer("B3", "", "callee facts", "%s", sym)
	}
	_, name, _ := splitMethodSym(sym)
	if !own(owner, sym) || name == "<init>" {
		return bridged, why
	}
	_, m := f.ownMethod(sym)
	switch {
	case m == nil:
		return bridged, why
	case m.K == "Refused" && bridged != nil && why == nil && Library(f.d.in) &&
		(contains(m.Mods, "static") || bridged.Static && (bridged.Template == "" ||
			strings.HasPrefix(bridged.Template, "(cast(")) || strings.Contains(bridged.Template, "$0")):
		// M5: the class's own pending static member (a native: Double#doubleToRawLongBits) has an engine binding, or
		// any own member a library.json intrinsic (no receiver: NullPointerException#getExtendedNPEMessage) or a
		// binding whose template casts its result (M4: Thread's own currentThread()), or an instance native's binding
		// that names its receiver ($0: FileInputStream's read0 reads this.fd.fd, engines-6), which the whole-library
		// compile's callee facts answered with
		return bridged, nil
	case m.K == "Refused":
		return nil, &Refusal{Form: "calls a pending member", Detail: m.Element, Slice: "facts"}
	case bridged != nil:
		return bridged, nil
	}
	// the IR declares a member the translator's environment can't call (its signature didn't resolve there)
	fact := &CalleeFact{D: m.DName, Static: contains(m.Mods, "static"), Varargs: m.Varargs, Member: m.Element,
		Attrs: m.Attrs, Packed: m.Varargs}
	for _, p := range m.Params {
		if strings.HasPrefix(p.Type, "T") {
			fact.Params = append(fact.Params, p.Type) // R27: the D parameter is the template's own (B43)
			continue
		}
		fact.Params = append(fact.Params, Erase(p.Type, nil))
	}
	return fact, nil
}

func (f *DeclFacts) Delegation(owner *Node, sym string, self bool, n int) (*CalleeFact, *Refusal) {
	if f.calls == nil {
		return nil, Defer("B3", "", "delegation facts", "%s", sym)
	}
	return f.calls.Delegation(owner, sym, self, n)
}

func (f *DeclFacts) Inherited(owner *Node, sym string) (*FieldFact, *Refusal) {
	if f.calls == nil {
		return nil, Defer("B3", "", "inherited field facts", "%s", sym)
	}
	return f.calls.Inherited(owner, sym)
}

// LibraryMode reports whether the declarations are the whole-library compile's (ADR-038).
func (f *DeclFacts) LibraryMode() bool { return Library(f.d.in) }

// ObjectConversion is how an expression of a reference type becomes Java's Object in the whole-library compile
// (ADR-038 decision 2, R23 for compiled code): a class the library declares converts implicitly (it extends the root
// class); an interface or a type variable converts through D's dynamic cast to the root class; a String, an array, a
// druntime Throwable or a type outside the library has no D form yet. dtype is the root class's D spelling.
func (f *DeclFacts) ObjectConversion(owner *Node, sig string) (cast bool, dtype string, imports []string,
	refusal *Refusal) {
	root, imps, r := f.TypeD(owner, nil, sigObject)
	if r != nil {
		return false, "", nil, r
	}
	switch {
	case sig == sigObject || sig == sigNull:
		return false, root, imps, nil
	case strings.HasPrefix(sig, "T"):
		return true, root, imps, nil
	case sig == sigString || strings.HasPrefix(sig, "["):
		return false, "", nil, &Refusal{Form: "conversion to Object", Detail: sig + " is no D class (R23)",
			Slice: "rulebook", Rule: "R23"}
	}
	t, err := parseSig(sig)
	if err != nil || t.kind != 'L' {
		return false, "", nil, &Refusal{Form: "conversion to Object", Detail: sig, Slice: "rulebook", Rule: "R23"}
	}
	dt := f.d.byID[canonicalOf(t.name)]
	switch {
	case dt == nil || dt.node.DKind == "":
		return false, "", nil, &Refusal{Form: "conversion to Object", Detail: sig + " is not declared",
			Slice: "rulebook", Rule: "R23"}
	case dt.throwable:
		return false, "", nil, &Refusal{Form: "conversion to Object", Detail: sig + " extends druntime's Throwable",
			Slice: "rulebook", Rule: "R23"}
	case dt.javaIfc:
		return true, root, imps, nil
	}
	return false, root, imps, nil
}

// InterfaceAdapter is the base class of a lambda's or a local class's declaration implementing an interface (the
// whole-library compile's call facts give it, R3): "" when it has no default methods.
func (f *DeclFacts) InterfaceAdapter(owner *Node, sig string) (string, []string, *Refusal) {
	if a, ok := f.calls.(interfaceAdapter); ok {
		return a.InterfaceAdapter(owner, sig)
	}
	return "", nil, nil
}
