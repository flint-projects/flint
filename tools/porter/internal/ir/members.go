// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/tables"
)

// The members pass (L5): every declaration's D shape, with the porter's rules and reasons (skeleton.go Derive,
// deriveFields, deriveMethod, deriveConstructor; accessors.go DeriveAccessor; generics.go genericMethod; hand.go
// withHand; overloads.go overloadAliases), from the IR's typed declarations instead of tree-sitter text.

// fileLine are R8's caller-location parameters, as a Throwable family's D constructors declare them.
const (
	fileParam = "string file = __FILE__"
	lineParam = "size_t line = __LINE__"
)

func (d *declarer) membersAll() {
	for _, dt := range d.types {
		if dt.refused == "" {
			d.members(dt)
		}
		if dt.refused != "" {
			d.report.Refused[dt.id] = dt.refused
			dt.node.DKind = "" // not declared: the refusal is the type's
		}
	}
	// a refused nested type is a pending member of its outer type (I7): the Refused node stands beside the Type,
	// which stays (undeclared, no dKind) so the symbols its members declare still resolve (I3)
	for _, dt := range d.types {
		if dt.outer == nil || dt.outer.refused != "" {
			continue
		}
		reason := ""
		switch {
		case dt.refused != "":
			reason = "a nested " + dt.node.JavaKind + " (R13): " + dt.refused
		case dt.node.DKind == "":
			reason = "a nested " + dt.node.JavaKind + " (R13)"
		}
		if reason == "" {
			continue
		}
		o := dt.outer.node
		o.Members = append(o.Members, &Node{K: "Refused", Form: "nested type", Element: dt.id, Why: reason,
			By: MembersName, Implicit: true})
	}
}

// declPending replaces a member by a Refused node: I7's pending member, with the porter's reason.
func declPending(t, m *Node, reason string) {
	for i, x := range t.Members {
		if x == m {
			t.Members[i] = &Node{K: "Refused", Form: "member", Element: m.Element, Why: reason, Sym: m.Sym,
				Mods: PendingMods(m), By: MembersName, Implicit: true}
			return
		}
	}
}

// PendingMods are the Java modifiers a pending method keeps (Refused.mods, minor 8): whether it is static decides which
// binding facts it may take (M5: a class's own static native, Double#doubleToRawLongBits, takes its engine binding).
// A field keeps none: its pending reason is all its readers need.
func PendingMods(m *Node) []string {
	if m.K != "Method" {
		return nil
	}
	return m.Mods
}

// members lowers one type's declarations.
func (d *declarer) members(dt *declType) {
	t := dt.node
	src := d.in.Source(dt.id)
	dt.hand = d.in.Hand(dt.id)
	dt.handNames = map[string]bool{}
	if dt.hand != nil {
		for _, n := range dt.hand.Names {
			dt.handNames[n] = true
		}
		d.dropHandMembers(dt)
	}
	dt.facts = d.in.Facts(dt.id)
	facts := dt.facts
	if facts == nil {
		facts = &BaseFacts{}
	}
	if dt.info != nil {
		dt.throwable = dt.info.Throwable
	}
	if facts.HasOverloads {
		dt.overloads = facts.Overloads
	}
	if dt.throwable && !facts.HasOverloads {
		parent := ""
		if dt.info != nil {
			parent = dt.info.Parent
		}
		if tables.Druntime(parent) == "" {
			dt.refused = "a Throwable subclass whose D base constructors are unknown"
			return
		}
		dt.overloads = [][]string{{"string msg", "string file = __FILE__", "ulong line = cast(ulong)__LINE__",
			"Throwable nextInChain = null"}}
	}
	if dt.throwable {
		found := false
		for _, p := range dt.overloads {
			for i := 0; i+1 < len(p); i++ {
				if p[i] == "string file = __FILE__" && p[i+1] == "ulong line = cast(ulong)__LINE__" {
					found = true
				}
			}
		}
		dt.throwable = found
	}
	typeRules := map[string]bool{}
	bases, baseSymbols, err := d.bases(dt, typeRules)
	if err != "" {
		dt.refused = err
		return
	}
	t.Bases = bases
	t.Element = dt.id
	var typeParams []string
	for _, tp := range t.TypeParams {
		typeParams = append(typeParams, body.DName(tp.Name))
	}
	dt.elementMethods = elementBaseMethods(typeParams, bases, baseSymbols, facts.Methods, facts.Bases)
	if dt.elementMethods != nil {
		dt.elementParam = typeParams[0]
	}
	// fields
	for _, m := range append([]*Node(nil), t.Members...) {
		if m.K != "Field" {
			continue
		}
		if why, typeRefusal := d.field(dt, m); why != "" {
			if typeRefusal {
				dt.refused = why
				return
			}
			declPending(t, m, why)
		}
	}
	for _, m := range t.Members {
		if m.K == "Init" {
			dt.computed = true
		}
	}
	// constructors
	var ctors []*Node
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "ctor" && m.Origin != "mandated" {
			ctors = append(ctors, m)
		}
	}
	for _, m := range ctors {
		if len(ctors) == 1 && len(m.Params) == 0 && !dt.computed && !dt.iface && contains(m.Mods, "public") &&
			!dt.throwable && trivialCtor(m) {
			m.Origin, m.By = "implicit", MembersName // D's implicit default constructor: a row, no text
			m.Rules = nil
			continue
		}
		if why := d.ctor(dt, m); why != "" {
			declPending(t, m, why)
		}
	}
	// methods
	declared := map[string][][]string{}
	javaObject := false
	for _, m := range append([]*Node(nil), t.Members...) {
		if m.K != "Method" || m.Role != "method" || m.Origin == "mandated" {
			continue
		}
		why := d.method(dt, m)
		if why != "" {
			declPending(t, m, why)
			continue
		}
		sig := signatureOf(m)
		if _, ok := tables.R11Head(sig); ok && !Library(d.in) {
			javaObject = true // the compiled root class carries R11's mapping once (ADR-038 decision 2)
		}
		var params []string
		for _, p := range m.Params {
			params = append(params, objectForParams(canonicalDType(p.DType), t.TypeParams))
		}
		declared[m.DName] = append(declared[m.DName], params)
	}
	// the head: R13's static, Java's abstract and final, R25's final class
	var mods []string
	if src != nil {
		mods = append(mods, src.Deprecated...)
	}
	// a nested type hoisted beside a generic outer type (R13) is a module-level class: no static
	hoisted := dt.outer != nil && len(dt.outer.node.TypeParams) > 0
	if dt.outer != nil && !hoisted && !dt.iface && (contains(t.Mods, "static") || t.JavaKind != "class" ||
		dt.outer.node.JavaKind == "interface") {
		mods = append(mods, "static")
	}
	for _, m := range []string{"abstract", "final"} {
		if contains(t.Mods, m) && !dt.iface {
			mods = append(mods, m)
		}
	}
	if dt.plan.Kind == "final class" && !contains(mods, "final") {
		mods = append(mods, "final")
	}
	t.DMods = mods
	if src != nil {
		t.Doc = src.Doc
	}
	// mixins: R3's Defaults of each interface, then R11's JavaObject
	t.Mixins = nil
	if !dt.javaIfc {
		t.Mixins = d.defaultsOf(dt, bases)
	}
	if javaObject {
		t.Mixins = append(t.Mixins, "JavaObject") // R11 (with every body available: no --strip-pending)
	}
	// overload aliases: D would hide a base's other overloads of a name the type declares (overloads.go)
	if d.in.Emit() {
		for _, a := range overloadAliases(declared, bases, baseSymbols, facts.Bases) {
			t.Members = append(t.Members, &Node{K: "Alias", Name: a[0], Target: a[1], By: MembersName, Implicit: true})
		}
	}
	if dt.hand != nil {
		text := strings.Join(dt.hand.Lines, "\n")
		t.Members = append(t.Members, &Node{K: "HandBlock", Type: "L" + strings.ReplaceAll(strings.TrimPrefix(t.Sym,
			"T:"), ".", "/") + ";", Names: dt.hand.Names, Text: text,
			Digest: digestText(text), By: MembersName, Implicit: true})
	}
	t.Rules = sortedRules(typeRules)
	var tp []string
	for _, p := range t.TypeParams {
		p.DName = body.DName(p.Name)
		tp = append(tp, p.DName)
	}
	t.Imports = nil
	for name, symbol := range dt.sp.imports {
		t.Imports = append(t.Imports, name+"="+symbol)
	}
	sort.Strings(t.Imports)
	t.By = MembersName
}

// trivialCtor reports whether a constructor's body is empty or only `super();`.
func trivialCtor(m *Node) bool {
	if m.Body == nil || m.Body.K != "Block" {
		return false
	}
	for _, s := range m.Body.Stmts {
		if s.K == "CtorCall" && s.Kind == "super" && len(s.Args) == 0 && s.Outer == nil {
			continue
		}
		return false
	}
	return true
}

// dropHandMembers removes what a port:hand block declares (withHand): the Java fields, methods, constructors and
// nested types of a name it declares, and Java's private instance fields (its design holds the state).
func (d *declarer) dropHandMembers(dt *declType) {
	names := dt.handNames
	var kept []*Node
	for _, m := range dt.node.Members {
		drop := false
		switch m.K {
		case "Field":
			drop = contains(m.Mods, "private") && !contains(m.Mods, "static") || names[body.DName(m.Name)] ||
				names[body.DName(m.Name)+"_"]
		case "Method":
			if m.Role == "ctor" {
				drop = names["this"]
			} else {
				drop = names[body.DName(m.Name)]
			}
		case "Type":
			drop = names[body.DName(lastOf(typeID(m)))]
		}
		if !drop {
			kept = append(kept, m)
		}
	}
	dt.node.Members = kept
}

// signatureOf is a method's element ID after the '#'.
func signatureOf(m *Node) string {
	_, sig, _ := strings.Cut(m.Element, "#")
	return sig
}

// bases are the type's D base list (superclass first), each base's described symbol (as the D facts key a base's
// signatures), or the refusal of the type.
func (d *declarer) bases(dt *declType, rules map[string]bool) ([]string, []string, string) {
	t := dt.node
	var bases, symbols []string
	add := func(sig string) string {
		b, err := d.baseName(dt, sig, rules)
		if err != "" {
			return err
		}
		bases = append(bases, b)
		symbols = append(symbols, d.describedSymbol(sig))
		return ""
	}
	// the whole-library compile: every class extends the compiled root class (ADR-038 decision 2)
	rootSuper := Library(d.in) && t.Super == sigObject && dt.id != "java.lang.Object"
	if t.Super != "" && (t.Super != sigObject || rootSuper) && !dt.javaIfc {
		if err := add(t.Super); err != "" {
			return nil, nil, err
		}
	}
	interfaces := d.javaInterfaces(dt)
	if dt.plan != nil && dt.plan.HasInterfaces {
		interfaces = nil
		for _, written := range dt.plan.Interfaces {
			found := ""
			for _, i := range dt.node.Interfaces {
				if c, err := parseSig(i); err == nil && c.kind == 'L' &&
					(lastOf(canonicalOf(c.name)) == strings.SplitN(written, "<", 2)[0] ||
						canonicalOf(c.name) == strings.SplitN(written, "<", 2)[0]) {
					found = i
				}
			}
			if found == "" {
				return nil, nil, refuseDecl("type %s does not resolve to a pinned type", written).msg
			}
			if c, _ := parseSig(found); !tables.DroppedBase(canonicalOf(c.name)) {
				interfaces = append(interfaces, found)
			}
		}
	}
	for _, i := range interfaces {
		if err := add(i); err != "" {
			return nil, nil, err
		}
	}
	return bases, symbols, ""
}

// baseName spells one base (BaseName, GenericBaseName).
func (d *declarer) baseName(dt *declType, sig string, rules map[string]bool) (string, string) {
	t, err := parseSig(sig)
	if err != nil || t.kind != 'L' {
		return "", "generic base " + sig
	}
	full := canonicalOf(t.name)
	sp := *dt.sp
	sp.rules = rules
	if len(t.args) > 0 {
		spelled, err := sp.generic(full, lastOf(full), d.in.Type(full), t.args, false, true, false)
		if err != nil {
			msg := err.Error()
			if strings.HasPrefix(msg, "generic type ") {
				return "", "generic base " + strings.TrimPrefix(msg, "generic type ")
			}
			return "", msg
		}
		return spelled, ""
	}
	if dr := tables.Druntime(full); dr != "" {
		return dr, ""
	}
	info := d.in.Type(full)
	dsym := sp.rowD(full, info)
	if dsym == "" {
		return "", "base " + full + " is not mapped to a D symbol"
	}
	if info != nil && len(info.Params) > 0 && len(info.Arity) == 2 && info.Arity[1] != 0 {
		return "", "raw generic type " + full
	}
	spelled, name, symbol := sp.nestedRef(full, dsym)
	if Library(d.in) {
		spelled = sp.bind(spelled, name, symbol)
	} else {
		sp.use(name, symbol)
	}
	return spelled, ""
}

// describedSymbol is what the D facts describe for a base: its template instantiated over Object, or its symbol.
func (d *declarer) describedSymbol(sig string) string {
	t, err := parseSig(sig)
	if err != nil || t.kind != 'L' {
		return ""
	}
	full := canonicalOf(t.name)
	info := d.in.Type(full)
	if info == nil || info.D == "" {
		return ""
	}
	if len(info.Params) == 0 || len(info.Arity) == 2 && info.Arity[1] == 0 {
		return info.D
	}
	objects := make([]string, len(info.Params))
	for i := range objects {
		objects[i] = "Object"
	}
	return info.D + "!(" + strings.Join(objects, ",") + ")"
}

// defaultsOf are the D interfaces whose `mixin template Defaults` a class mixes in (R3): a landed D interface by
// what it declares, else a Java interface (plan kind interface) whose manifest declares default methods.
func (d *declarer) defaultsOf(dt *declType, bases []string) []string {
	var found []string
	interfaces := d.javaInterfaces(dt)
	offset := len(bases) - len(interfaces)
	facts := dt.facts
	for i, sig := range interfaces {
		if offset+i < 0 || offset+i >= len(bases) {
			continue
		}
		c, err := parseSig(sig)
		if err != nil || c.kind != 'L' {
			continue
		}
		full := canonicalOf(c.name)
		info := d.in.Type(full)
		if facts != nil && facts.HasDDefaults && info != nil && info.D != "" {
			if contains(facts.DDefaults, info.D) {
				found = append(found, bases[offset+i]+".Defaults")
			}
			continue
		}
		if info == nil {
			continue
		}
		if info.Plan != nil && info.Plan.Kind != "" && info.Plan.Kind != "interface" {
			continue
		}
		if info.DefaultMethods {
			found = append(found, bases[offset+i]+".Defaults")
		}
	}
	return found
}

// ---- fields ----

// AtomicSlots says whether a volatile reference field lands on ProcessSlot (decision 4) in the emitted tree: the
// emitter declares it so, B46 lowers its reads and writes, the body translator refuses them. Off until the coordinator
// decides the cap: ProcessSlot!(T) costs a leaf 6 to 10 DMD template instances (KeyFactory 53 -> 63, KeyGenerator
// 53 -> 59, SecretKeyFactory 51 -> 57, each above the +10 % stop) and its instance lands in the package's first object
// (coordination notes/engine-reports/ir-bodies-land.md). Until then a reference keeps main's handling: members
// declares its ProcessSlot storage for the comparison, the emitter a plain field, and its accesses wait (B4).
var AtomicSlots = false

// defaultLiteral reports whether a Java literal spells a field's default value: a volatile field may keep one.
func defaultLiteral(text string) bool {
	switch text {
	case "false", "0", "0L", "0l", "null":
		return true
	}
	return false
}

// atomicWhy is why a volatile instance field has no atomic storage (decision 4), else "": flint:conc's ProcessWord
// holds an integral or a boolean, ProcessSlot a class or interface reference, both private state that starts at
// Java's default value (an initializer other than the default's literal would need the constructors to store it); a
// public or protected one would put the atomic type in the API.
func atomicWhy(f *Node, visibility, initializer string) string {
	switch {
	case visibility == "public" || visibility == "protected":
		return "a " + visibility + " volatile field (decision 4: atomic storage is private state)"
	case isFloating(f.Type):
		return "a volatile " + primD(f.Type) + " field (decision 4: ProcessWord holds an integral or a boolean)"
	case initializer != "" && !defaultLiteral(initializer):
		return "a volatile field with an initializer (decision 4)"
	case isPrim(f.Type):
		return ""
	case f.DType == "Any" || f.DType == "string" || isArray(f.Type) || strings.HasSuffix(f.DType, "]"):
		return "a volatile " + f.DType + " field (decision 4: ProcessSlot holds a class or interface reference)"
	}
	return ""
}

// field lowers one field (deriveFields): the reason it is pending, and whether that refuses the type (a private
// instance field is state every body needs, unless the plan says the state is hand-designed).
func (d *declarer) field(dt *declType, f *Node) (string, bool) {
	why := d.fieldWhy(dt, f)
	f.Rules = sortedRules(d.ruleSet(f))
	if why == "" {
		return "", false
	}
	private := contains(f.Mods, "private") && !contains(f.Mods, "static")
	// a hand-designed state (plan "hand"), or the whole-library compile's (ADR-038: the field is pending and the bodies
	// that need it are stubs), keeps the type
	return why, private && (dt.plan == nil || dt.plan.State != "hand" && dt.plan.State != "compiled")
}

func (d *declarer) fieldWhy(dt *declType, f *Node) string {
	src := d.in.Source(f.Element)
	if src != nil && src.Unknown != "" {
		return src.Unknown
	}
	static := contains(f.Mods, "static")
	visibility := visibilityOf(f.Mods, dt.javaIfc)
	d.takeSpelled(f)
	rules := d.ruleSet(f)
	if src != nil {
		f.Doc = src.Doc
	}
	if dt.javaIfc || static {
		if static && !dt.javaIfc && f.Name == "serialVersionUID" {
			f.Storage = "skipped" // Java serialization is out of scope: no declaration and no row
			return ""
		}
		if !dt.javaIfc && !contains(f.Mods, "final") {
			return "mutable static state"
		}
		f.Storage = StorageConstant // B33: constants decides its value, or that it is pending
		f.DMods = nil
		if visibility != "public" {
			f.DMods = append(f.DMods, visibility)
		}
		f.DMods = append(f.DMods, "enum")
		return ""
	}
	if f.Facts[ErasedFact] == "" {
		for _, name := range typeVarsOf(f.Type) {
			if elem := strings.TrimLeft(f.Type, "["); dt.sp.params[name] &&
				!(Library(d.in) && classType(elem) && strings.Contains(elem, "<")) {
				// CL97: in the whole-library compile a parameterized class type over the variables (`Node<E> next`,
				// `Node<K,V>[] table`) is a class reference, or an array of them, whose storage is the same for
				// every instance
				return "templated storage (jdk-port rule 3): a field over " + name
			}
		}
	}
	if err := d.errs[f]; err != nil {
		return err.msg
	}
	value, initializer := "", ""
	if src != nil && src.Literal != "" {
		value = " = " + literalText(src.Literal)
		initializer = strings.TrimSpace(src.Literal)
		f.Init = nil
	} else if f.Init != nil {
		initializer = "computed"
		dt.computed = true // Java runs the initializer in each constructor
		f.Init = nil
	}
	if value == "" {
		value = javaDefault(f.DType)
	}
	if value != "" {
		f.Init = &Node{K: "DSym", Callee: strings.TrimPrefix(value, " = "), T: f.Type, Implicit: true}
	}
	if contains(f.Mods, "volatile") {
		// coordinator decision 4: Java's volatile is sequentially consistent; the field is flint:conc's
		// ProcessWord (an integral or boolean) or ProcessSlot (a class or interface reference), declared shared.
		// calls lowers its reads and writes to their atomic loads and stores.
		if isPrim(f.Type) || AtomicSlots {
			if why := atomicWhy(f, visibility, initializer); why != "" {
				return why
			}
		}
		f.Storage = StorageAtomic
		if isPrim(f.Type) {
			f.DType = "shared ProcessWord"
		} else {
			f.DType = "shared ProcessSlot!(" + f.DType + ")"
		}
		f.Init = nil
	}
	if (visibility == "public" || visibility == "protected") && contains(f.Mods, "final") {
		rules["R24"] = true
		if f.Storage == "" {
			f.Storage = StorageAccessor
		}
		f.DMods = []string{"private"}
		return ""
	}
	if f.Storage == "" {
		f.Storage = StoragePlain
	}
	f.DMods = nil
	if visibility != "public" {
		f.DMods = append(f.DMods, visibility)
	}
	return ""
}

// typeVarsOf are the type variables a signature names.
func typeVarsOf(sig string) []string {
	var out []string
	for i := 0; i < len(sig); i++ {
		if sig[i] == 'T' && (i == 0 || strings.ContainsRune("[;<+-*!", rune(sig[i-1]))) {
			j := strings.IndexByte(sig[i:], ';')
			if j < 0 {
				break
			}
			out = append(out, sig[i+1:i+j])
			i += j
		}
	}
	return out
}

// javaDefault is the initializer giving a field Java's default where D's .init differs (float, double, wchar).
func javaDefault(dtype string) string {
	switch dtype {
	case "float":
		return " = 0.0f"
	case "double":
		return " = 0.0"
	case "wchar":
		return " = 0"
	}
	return ""
}

// literalText is a Java literal as D spells it (LiteralText): integral literals without `_`, a long's `L`, D-Scanner's
// digit groups; anything else as written.
func literalText(text string) string {
	text = strings.TrimSpace(text)
	if text == "" || !strings.ContainsRune("-0123456789", rune(text[0])) {
		return text
	}
	text = strings.ReplaceAll(text, "_", "")
	if strings.HasSuffix(text, "l") {
		text = text[:len(text)-1] + "L"
	}
	neg := strings.HasPrefix(text, "-")
	digits := strings.TrimPrefix(text, "-")
	suffix := ""
	for len(digits) > 0 && strings.ContainsRune("LUlu", rune(digits[len(digits)-1])) {
		suffix = digits[len(digits)-1:] + suffix
		digits = digits[:len(digits)-1]
	}
	if digits == "" || digits[0] == '0' {
		return text
	}
	for _, c := range digits {
		if c < '0' || c > '9' {
			return text
		}
	}
	out := tables.GroupDigits(digits) + suffix
	if neg {
		out = "-" + out
	}
	return out
}

// ---- constructors ----

// ctor lowers one constructor (deriveConstructor): its reason when pending.
func (d *declarer) ctor(dt *declType, m *Node) string {
	src := d.source(m)
	if src != nil && src.Unknown != "" {
		return src.Unknown
	}
	if len(m.TypeParams) > 0 {
		return "a generic constructor"
	}
	rules := d.ruleSet(m)
	for i, p := range m.Params {
		if why := d.paramWhy(dt, m, p, i, src); why != "" {
			return why
		}
		nullable := src != nil && i < len(src.Params) && src.Params[i].Nullable
		if dt.throwable && nullable && p.Type == sigString {
			nullable = false // R26: an exception's detail message stays a plain string
			rules["R26"] = true
		}
		sp := *dt.sp
		sp.rules = rules
		if spelled, err := sp.typeD(p.Type, nullable, false, true); err == nil {
			p.DType = spelled
		}
	}
	var mods []string
	if src != nil {
		mods = append(mods, src.Deprecated...)
		m.Doc = src.Doc
	}
	if v := visibilityOf(m.Mods, false); v != "public" {
		mods = append(mods, v)
	}
	m.DMods = mods
	m.Attrs = nil
	if dt.throwable && dt.overloads != nil {
		m.Params = append(m.Params,
			&Node{K: "Param", Local: "F", Name: "file", Type: sigString, DType: "string", DName: "file",
				Init: &Node{K: "DSym", Callee: "__FILE__", T: sigString, Implicit: true}, Implicit: true},
			&Node{K: "Param", Local: "N", Name: "line", Type: "J", DType: "size_t", DName: "line",
				Init: &Node{K: "DSym", Callee: "__LINE__", T: "J", Implicit: true}, Implicit: true})
		m.Attrs = []string{"pure", "nothrow"}
	}
	if attrs, ok := dt.plan.Methods[signatureOf(m)]; ok && len(attrs) > 0 {
		m.Attrs = withCtorAttributes(m.Attrs, attrs)
	}
	m.Rules = sortedRules(rules)
	m.By = MembersName
	return ""
}

// withCtorAttributes adds a plan's constructor attributes to the ones it has (planattrs.go).
func withCtorAttributes(have, attrs []string) []string {
	out := append([]string(nil), have...)
	for _, a := range attrs {
		if !contains(out, a) {
			out = append(out, a)
		}
	}
	return out
}

// arrayVarargs reports whether a varargs parameter is declared as the D array Java's callee receives (B57): any
// component but Object (R7's Any façade) or a type variable or generic type (R27). Callers the compiler lowers pack
// the trailing arguments; D's typesafe variadic `T[] a...` is not used, as its array may live on the caller's stack
// and Java lets the callee keep it.
func arrayVarargs(sig string) bool {
	if !isArray(sig) {
		return false
	}
	elem := strings.TrimLeft(sig, "[")
	return elem != sigObject && !genericSig(elem)
}

// paramWhy checks one parameter (parametersOf): R7's varargs, its annotations, its type.
func (d *declarer) paramWhy(dt *declType, m, p *Node, i int, src *SourceInfo) string {
	if p.Varargs && !arrayVarargs(p.Type) {
		return "varargs (R7)"
	}
	if src != nil && i < len(src.Params) {
		for _, a := range src.Params[i].Annotations {
			if !tables.Ignored(lastOf(a)) {
				return "parameter annotation @" + a
			}
		}
	}
	if err := d.errs[p]; err != nil {
		return err.msg
	}
	return ""
}

// ---- methods ----

// method lowers one method (deriveMethod): its reason when pending.
func (d *declarer) method(dt *declType, m *Node) string {
	src := d.source(m)
	if src != nil && src.Unknown != "" {
		return src.Unknown
	}
	if src != nil {
		m.Doc = src.Doc
	}
	sig := signatureOf(m)
	static := contains(m.Mods, "static")
	hasBody := m.Body != nil
	finalClass := dt.final || dt.plan.Kind == "final class"
	var own []string // R27: the member template's parameters
	if len(m.TypeParams) > 0 {
		private, final := contains(m.Mods, "private"), contains(m.Mods, "final") && !dt.javaIfc
		if !static {
			if d.in.Overrides(dt.id, sig) || src != nil && containsName(src.Annotations, "Override") {
				return "a generic method that overrides (R27: D templates are not virtual)"
			}
			if !private && !final && !finalClass {
				return "a generic virtual method (R27: D templates are not virtual)"
			}
		}
		if !hasBody {
			return "a generic method without a body"
		}
		for _, tp := range m.TypeParams {
			if static && dt.sp.params[tp.Name] {
				continue // R27: a static method's parameter named like its type's binds to it
			}
			own = append(own, tp.Name)
		}
	}
	if contains(m.Mods, "native") {
		return "a native method"
	}
	_, isObject := tables.R11Head(sig)
	if src != nil && src.Accessor != "" && !isObject && sig != "toString()" && !dt.iface {
		why, done := d.accessor(dt, m, src)
		if done {
			return why
		}
	}
	rules := d.ruleSet(m)
	name := body.DName(m.Name)
	if name != m.Name {
		rules["R19"] = true
	}
	var mods []string
	if src != nil {
		mods = append(append(mods, src.Deprecated...), src.Inline...)
	}
	if v := visibilityOf(m.Mods, dt.iface); v != "public" {
		mods = append(mods, v)
	}
	if static {
		mods = append(mods, "static")
	} else if isObject || sig == "toString()" {
		rules["R11"] = true
	}
	facts := dt.facts
	if facts == nil {
		facts = &BaseFacts{}
	}
	javaOverride := src != nil && containsName(src.Annotations, "Override")
	overrides := !static && !dt.iface && sig != "toString()" && d.in.Overrides(dt.id, sig)
	if overrides && dt.throwable && (!facts.HasMembers || Library(d.in)) {
		// the whole-library compile knows the chain down to druntime's root, which declares none of Java's Throwable
		// methods: a method only Java's Throwable declares (fillInStackTrace) overrides nothing in D (R8)
		if declared, known := d.in.ThrowableChain(dt.id, sig); known && !declared {
			overrides = false
		}
	}
	if overrides && facts.HasMembers && !contains(facts.Members, name) {
		return "overrides " + name + ", which the D base chain does not declare"
	}
	if overrides || !static && !dt.iface && (sig == "toString()" || javaOverride && contains(facts.Members, name)) {
		mods = append(mods, "override")
	}
	if !dt.iface && (contains(m.Mods, "abstract") || dt.javaIfc && !hasBody && !static) {
		mods = append(mods, "abstract")
	}
	if contains(m.Mods, "final") && !dt.final && !static {
		mods = append(mods, "final")
	}
	if head, ok := tables.R11Head(sig); ok && !Library(d.in) {
		// R11: `bool equals(Object other)`, `int hashCode()`
		open := strings.Index(head, "(")
		words := strings.Fields(head[:open])
		m.DType, m.DName = words[0], words[1]
		inner := strings.TrimSuffix(head[open+1:], ")")
		for i, p := range m.Params {
			if ptype, pname := splitDParam(inner); i == 0 && pname != "" {
				p.DType, p.DName = ptype, pname
			}
		}
	} else {
		d.takeSpelled(m)
		if m.Returns != "V" && m.DType == "" {
			if err := d.errs[m]; err != nil {
				return err.msg
			}
		}
		for i, p := range m.Params {
			if why := d.paramWhy(dt, m, p, i, src); why != "" {
				return why
			}
		}
		if !static && len(own) == 0 {
			params := make([]string, len(m.Params))
			for i, p := range m.Params {
				params[i] = p.DType + " " + p.DName
			}
			// only an override: an interface's redeclaration keeps R23's Any as an overload (the porter's rule)
			if r, ps, ok := elementSignature(dt.elementMethods[name], dt.elementParam, m.DType, params); ok &&
				contains(mods, "override") {
				// R27: the base's type parameter where Java declares Object (R23's Any)
				m.DType, params = r, ps
				for i := range m.Params {
					m.Params[i].DType, _ = splitDParam(ps[i])
				}
				if !anyWord.MatchString(r + " " + strings.Join(ps, ", ")) {
					delete(rules, "R23")
				}
				rules["R27"] = true
			}
			before := strings.Count(m.DType+strings.Join(params, ","), "ubyte")
			if r, ps, ok := baseSignature(facts.Methods[name], m.DType, params); ok {
				m.DType = r
				for i := range m.Params {
					m.Params[i].DType, _ = splitDParam(ps[i])
				}
				if strings.Count(r+strings.Join(ps, ","), "ubyte") > before {
					rules["R26"] = true // Java's byte[] is the base's ubyte slice
				}
			}
		}
		m.DName = name
	}
	m.TypeParams = filterTypeParams(m.TypeParams, own)
	m.DMods = mods
	m.Attrs = nil
	if attrs, ok := dt.plan.Methods[sig]; ok {
		m.Attrs = append([]string(nil), attrs...)
	}
	if contains(m.Mods, "default") {
		rules["R3"] = true
	}
	m.Rules = sortedRules(rules)
	m.By = MembersName
	return ""
}

// source is a member's source facts. A member no manifest lists has the element ID B1's spelling rule gives it; where
// the source spells a parameter type otherwise (an imported nested type, a qualified name), the source's spelling is
// the element's key, as the pre-IR porter keyed its row.
func (d *declarer) source(m *Node) *SourceInfo {
	src := d.in.Source(m.Element)
	if src != nil && src.Element != "" && src.Element != m.Element {
		m.Element = src.Element
	}
	return src
}

var anyWord = regexp.MustCompile(`\bAny\b`)

// filterTypeParams keeps a method's type parameters that are its own template's.
func filterTypeParams(tps []*Node, own []string) []*Node {
	var out []*Node
	for _, tp := range tps {
		if contains(own, tp.Name) {
			tp.DName = body.DName(tp.Name)
			out = append(out, tp)
		}
	}
	return out
}

func containsName(list []string, name string) bool {
	for _, a := range list {
		if a == name || lastOf(a) == name {
			return true
		}
	}
	return false
}

// accessor lowers R6's accessor (DeriveAccessor): (its reason when pending, whether it decided the member). A
// package-private or private accessor is an ordinary method.
func (d *declarer) accessor(dt *declType, m *Node, src *SourceInfo) (string, bool) {
	if dt.plan.Storage != "" && dt.plan.Storage != "erased" {
		return "the type has templated storage", true
	}
	visibility := ""
	for _, v := range []string{"public", "protected"} {
		if contains(m.Mods, v) {
			visibility = v
			break
		}
	}
	if visibility == "" {
		return "", false
	}
	var field *Node
	for _, f := range dt.node.Members {
		if (f.K == "Field" || f.K == "Refused") && f.Sym != "" && strings.HasSuffix(strings.Split(f.Sym, ":")[1],
			"."+src.Accessor) {
			field = f
		}
	}
	fieldNullable := false
	if field != nil {
		if fs := d.in.Source(field.Element); fs != nil {
			fieldNullable = fs.Nullable
		}
	}
	for _, a := range src.Annotations {
		if a != "Override" && a != "Nullable" && a != "SuppressWarnings" {
			return "annotation @" + a, true
		}
	}
	rules := d.ruleSet(m)
	name := body.DName(m.Name)
	if name != m.Name {
		rules["R19"] = true
	}
	mods := []string{visibility}
	facts := dt.facts
	if facts == nil {
		facts = &BaseFacts{}
	}
	if !tables.ValueKind(dt.plan.Kind) && (d.in.Overrides(dt.id, signatureOf(m)) ||
		containsName(src.Annotations, "Override") && contains(facts.Members, name)) {
		mods = append(mods, "override")
	}
	if contains(m.Mods, "final") && dt.plan.Kind != "final class" && dt.plan.Kind != "struct" {
		mods = append(mods, "final")
	}
	kind := "getter"
	if len(m.Params) > 0 {
		kind = "setter"
	}
	var attrs []string
	if dt.plan.HasAccessors {
		attrs = append(attrs, dt.plan.Accessors[kind]...)
	}
	jdkDefault := !dt.plan.HasAccessors && kind == "getter" && !tables.ValueKind(dt.plan.Kind) &&
		dt.plan.Defaults != nil && dt.plan.Defaults[kind] != nil
	if jdkDefault {
		attrs = append([]string(nil), dt.plan.Defaults[kind]...)
	}
	sp := *dt.sp
	sp.rules = rules
	if kind == "getter" {
		dtype, err := sp.typeD(m.Returns, src.Nullable || fieldNullable, false, false)
		if err != nil {
			return err.Error(), true
		}
		m.DType = dtype
		if jdkDefault && !constReturnable(dtype) {
			var kept []string
			for _, a := range attrs {
				if a != "const" {
					kept = append(kept, a)
				}
			}
			attrs = kept
		}
	} else {
		p := m.Params[0]
		nullable := fieldNullable
		if len(src.Params) > 0 {
			nullable = nullable || src.Params[0].Nullable
			for _, a := range src.Params[0].Annotations {
				if a != "Nullable" {
					return "parameter annotation @" + a, true
				}
			}
		}
		dtype, err := sp.typeD(p.Type, nullable, false, false)
		if err != nil {
			return err.Error(), true
		}
		p.DType = dtype
		m.DType = "void"
	}
	if mods[0] == "public" {
		mods = mods[1:]
	}
	m.DName, m.DMods, m.Attrs, m.Origin = name, mods, attrs, "accessor"
	m.Rules = sortedRules(rules)
	m.By = MembersName
	return "", true
}

// constReturnable reports whether a const getter can return the type (a value, not a mutable class or array).
func constReturnable(dtype string) bool {
	switch dtype {
	case "bool", "byte", "ubyte", "short", "ushort", "int", "uint", "long", "ulong", "float", "double", "real", "char",
		"wchar", "dchar", "string":
		return true
	}
	if inner, ok := strings.CutPrefix(dtype, "Nullable!"); ok {
		return constReturnable(strings.TrimSuffix(strings.TrimPrefix(inner, "("), ")"))
	}
	return false
}

// objectForParams spells a type's template parameters as Object, as a base instantiated over Object describes them.
func objectForParams(t string, params []*Node) string {
	for _, p := range params {
		t = replaceWord(t, body.DName(p.Name), "Object")
	}
	return t
}

// replaceWord replaces whole-word occurrences of word.
func replaceWord(s, word, with string) string {
	var b strings.Builder
	isWord := func(c byte) bool {
		return c == '_' || c >= '0' && c <= '9' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
	}
	for i := 0; i < len(s); {
		if strings.HasPrefix(s[i:], word) && (i == 0 || !isWord(s[i-1])) &&
			(i+len(word) == len(s) || !isWord(s[i+len(word)])) {
			b.WriteString(with)
			i += len(word)
			continue
		}
		b.WriteByte(s[i])
		i++
	}
	return b.String()
}

// overloadAliases are the [name, Base.name] aliases a generated type needs: for each method name it declares, each
// direct base declaring the name with a parameter list the type doesn't (D would hide the base's other overloads).
func overloadAliases(declared map[string][][]string, bases, symbols []string,
	byBase map[string]map[string][]DSig) [][2]string {
	names := make([]string, 0, len(declared))
	for n := range declared {
		if !tables.ObjectMember(n) {
			names = append(names, n)
		}
	}
	sort.Strings(names)
	var out [][2]string
	for _, name := range names {
		ours := map[string]bool{}
		for _, params := range declared[name] {
			ours[strings.Join(params, ",")] = true
		}
		for i, symbol := range symbols {
			if symbol == "" || i >= len(bases) {
				continue
			}
			for _, sig := range byBase[symbol][name] {
				var params []string
				for _, p := range sig.Params {
					t, _ := splitDParam(p)
					params = append(params, canonicalDType(t))
				}
				if !ours[strings.Join(params, ",")] {
					out = append(out, [2]string{name, bases[i] + "." + name})
					break
				}
			}
		}
	}
	return out
}
