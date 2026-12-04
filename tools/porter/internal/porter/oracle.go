// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"

	"flint/tools/porter/internal/tables"
)

// The body oracle's run (porter-plan gate (c)): goldens recorded on the pinned Temurin under
// api/port-oracle/<upstream>-<tag>/<type>.json, a `port:oracle` unittest per body generated beside its type, and a
// runner that executes exactly those unittests on DMD and LDC. With --oracle, a translated body lands only when its
// replay passes on both.

// OracleJava is the pinned Java runtime under the API cache.
const OracleJava = "temurin-jdk-21.0.13+9"

type oracleInfo struct {
	element, typeID, project, tag string
	name                          string // Java's method name
	dClass, dMember               string
	static, receiver, ctor        bool
	params                        []body.JType
	returns                       body.JType
	digest                        string
	// set per oracle round: the constructor that makes a receiver, or a constructor body's observers; abstract
	// when the class is abstract and the object is a minimal concrete subclass's (oracle.json "receivers")
	maker     *classMember
	observers []*classMember
	abstract  bool
	hand      bool // a lane wrote it (a port:body region): never refused, reported
	literals  map[string][]body.Value
	extra     [][]body.Value    // a lane's own inputs from the golden file
	valid     [][]body.Value    // inputs built to pass the body's guards (oracle.json "library" validInputs)
	noOracle  string            // why a hand body can't be sampled
	blocks    string            // why the oracle never calls it on Temurin (body.Blocking)
	sandbox   string            // why it records and replays in a private directory of its own (body.Sandboxed)
	names     map[string]string // the D spelling of each reference parameter type (typed nulls in the replay)
	values    map[string]bool   // the reference parameter types that are D value types: never null
}

// classMember is a constructor or a zero-argument observer of a type, as the oracle can call it.
type classMember struct {
	element, name, dName string
	params               []body.JType
	returns              body.JType
	private              bool // a private constructor, which a subclass can't call
}

// arrays reports whether a constructor takes an array: such a constructor makes a receiver only when no other does,
// so the receivers recorded before arrays were sampled stay the same.
func (c *classMember) arrays() bool {
	for _, p := range c.params {
		if p.Kind == body.Array {
			return true
		}
	}
	return false
}

// classInfo is what the oracle needs of a type to make objects and look at them.
type classInfo struct {
	abstract, noCtors bool
	javaInterface     bool
	generic           bool // a generic class (R27): its D class is a template no minimal subclass names
	inner             bool // an inner (non-static) class (R13): made only through an outer object
	ctors, observers  []*classMember
	names             map[string]string // the D spelling of the constructors' reference parameter types
}

// noteClass records a type's constructors and observers whose types the oracle can sample and compare.
func (b *BodyTranslator) noteClass(ctx *context, env *typeEnv) {
	info := &classInfo{abstract: has(ctx.decl.Modifiers, "abstract") || ctx.javaInterface,
		javaInterface: ctx.javaInterface, noCtors: len(ctx.decl.Constructors) == 0, names: map[string]string{},
		generic: str(ctx.decl.TypeParameters) != "" || ctx.item.Outer != nil && str(ctx.item.Outer.Class.TypeParameters) != "",
		inner:   ctx.item.Outer != nil && !javaStatic(ctx.item.Outer.Class, ctx.decl)}
	typed := func(params []Param) ([]body.JType, bool) {
		var out []body.JType
		for _, p := range params {
			if p.Variadic {
				return nil, false
			}
			t, err := env.Type(p.TypeText())
			if err != nil || !body.Sampleable(t) {
				return nil, false
			}
			out = append(out, t)
			referenceName(env, t, info.names, false)
			if t.Kind == body.Array && t.Elem != nil {
				referenceName(env, *t.Elem, info.names, false)
			}
		}
		return out, true
	}
	for _, c := range ctx.decl.Constructors {
		if str(c.TypeParameters) != "" {
			continue
		}
		if params, ok := typed(c.Parameters); ok {
			info.ctors = append(info.ctors, &classMember{element: ctx.typeID + "#" + ctorSignature(c), name: "<init>",
				params: params, private: has(c.Modifiers, "private")})
		}
	}
	if info.noCtors {
		info.ctors = append(info.ctors, &classMember{element: ctx.typeID + "#<init>()", name: "<init>"})
	}
	for _, m := range ctx.decl.Methods {
		if has(m.Modifiers, "static") || len(m.Parameters) > 0 || str(m.TypeParameters) != "" ||
			has(m.Modifiers, "native") {
			continue
		}
		if _, isObject := tables.R11Head(Signature(m)); isObject {
			continue
		}
		t, err := env.Type(str(m.Type) + str(m.Dimensions))
		if err != nil || (t.Kind != body.Prim && t.Kind != body.Str) {
			continue
		}
		info.observers = append(info.observers, &classMember{element: ctx.typeID + "#" + Signature(m), name: m.Name,
			dName: DName(m.Name), returns: t})
	}
	b.mu.Lock()
	b.classes[ctx.typeID] = info
	b.mu.Unlock()
}

// declared is the set of a derived type's elements its D text declares.
func declared(d *Derived) map[string]bool {
	out := map[string]bool{}
	for _, el := range d.RowKeys {
		if !d.IsBody(el) {
			out[el] = true
		}
	}
	return out
}

// plan sets a body's receiver constructor or observers for this round; "" when it has an oracle, else why not.
func (b *BodyTranslator) plan(info *oracleInfo, d *Derived) string {
	b.mu.Lock()
	class := b.classes[info.typeID]
	b.mu.Unlock()
	info.maker, info.observers, info.abstract = nil, nil, false
	if why := oracleable(info); why != "" {
		return why
	}
	if !info.ctor && (info.static || !info.receiver) {
		return ""
	}
	if class == nil || class.javaInterface || class.abstract && !tables.ReceiverRules().AbstractSubclass {
		return "an abstract class's body that reads its object"
	}
	if class.abstract && class.generic {
		return "an abstract generic class's body that reads its object (no minimal subclass of a D template)"
	}
	info.abstract = class.abstract
	if class.inner {
		return "an inner class's body: its object needs an outer object (R13)"
	}
	if d == nil {
		return "the type is not emitted"
	}
	have := declared(d)
	if info.ctor {
		for _, o := range class.observers {
			if have[o.element] && o.element != info.element {
				info.observers = append(info.observers, o)
			}
		}
		return ""
	}
	if info.ctor && info.abstract && class.privateCtor(info.element) {
		return "an abstract class's private constructor, which no subclass can call"
	}
	for _, arrays := range []bool{false, true} {
		for _, c := range class.ctors {
			usable := have[c.element] || (class.noCtors && !strings.Contains(d.Text, "@disable this();"))
			if usable && c.arrays() == arrays && !(info.abstract && c.private) &&
				(info.maker == nil || len(c.params) > len(info.maker.params)) {
				info.maker = c
			}
		}
		if info.maker != nil {
			return ""
		}
	}
	if len(class.ctors) > 0 && !class.noCtors {
		return "no declared constructor with sampleable parameters to make the receiver (the D port leaves " +
			"its constructors pending)"
	}
	return "no declared constructor with sampleable parameters to make the receiver"
}

// privateCtor reports whether a constructor body is a private constructor's.
func (c *classInfo) privateCtor(element string) bool {
	for _, k := range c.ctors {
		if k.element == element {
			return k.private
		}
	}
	return false
}

type replayText struct {
	text    string
	imports [][2]string // (name, symbol)
}

func (b *BodyTranslator) remember(ctx *context, s *sibling, res *body.Result, file *body.File) {
	if s == nil {
		return
	}
	ast := file.Find(s.line(), s.name())
	info := &oracleInfo{element: s.element, typeID: ctx.typeID, project: ctx.item.Project, tag: ctx.item.Tag,
		name: s.method.Name, dClass: replayClass(ctx.item), dMember: DName(s.method.Name), static: s.static,
		receiver: res.Receiver, ctor: s.ctor, params: s.params, returns: s.returns, digest: body.SourceDigest(ast),
		literals: body.Literals(ast), blocks: body.Blocking(ast), sandbox: body.Sandboxed(ast),
		names: map[string]string{}}
	info.names = paramNames(ctx, s)
	info.params = genericParams(ctx, s, info.params, info.names)
	b.mu.Lock()
	b.info[s.element] = info
	b.mu.Unlock()
}

// genericParams types each parameter of a generic interface that oracle.json's "interfaces" lists (List<String>,
// BiFunction<SSLEngine, List<String>, String>) as body.GenericName, its raw id with its type arguments' ids, and
// records its D spelling in names: the oracle samples it from the row's constructions. Other parameters are kept.
func genericParams(ctx *context, s *sibling, params []body.JType, names map[string]string) []body.JType {
	if s.method == nil || len(s.method.Parameters) != len(params) {
		return params
	}
	var out []body.JType
	for i, p := range s.method.Parameters {
		text, _ := StripAnnotations(p.TypeText())
		text = strings.TrimSpace(text)
		if p.Variadic || !strings.Contains(text, "<") || strings.HasSuffix(text, "]") {
			continue
		}
		name, ok := javaTypeID(ctx, text)
		raw, _ := body.SplitGeneric(name)
		if !ok || tables.InterfaceRow(raw) == nil {
			continue
		}
		scope := *ctx.scope
		scope.Used = newUsed() // the signature already imports what the spelling names
		d, err := DType(text, false, &scope, Rules{}, false, false)
		if err != nil {
			continue
		}
		if out == nil {
			out = append([]body.JType{}, params...)
		}
		out[i] = body.JType{Kind: body.Ref, Name: name}
		names[name] = d
	}
	if out == nil {
		return params
	}
	return out
}

// javaTypeID is a Java type text's id as the oracle's interface rows match it: a class's qualified name, a generic
// type's body.GenericName, a wildcard's bound (an unbounded one is java.lang.Object), a type variable's own name.
func javaTypeID(ctx *context, text string) (string, bool) {
	text, _ = StripAnnotations(text)
	text = strings.TrimSpace(wildcardRe.ReplaceAllString(strings.TrimSpace(text), ""))
	switch {
	case text == "?":
		return "java.lang.Object", true
	case strings.HasSuffix(text, "[]"):
		inner, ok := javaTypeID(ctx, text[:len(text)-2])
		return inner + "[]", ok
	case ctx.scope.TypeVariables[text] || ctx.scope.Params[text]:
		return text, true
	}
	base, arguments, generic := strings.Cut(text, "<")
	full, err := ctx.scope.Resolve(strings.TrimSpace(base))
	if err != nil {
		if t, ok := body.ParsePrimitive(base); ok {
			return t.Name, true
		}
		return "", false
	}
	if !generic {
		return full, true
	}
	var args []string
	for _, a := range SplitArguments(strings.TrimSuffix(strings.TrimSpace(arguments), ">")) {
		id, ok := javaTypeID(ctx, a)
		if !ok {
			return "", false
		}
		args = append(args, id)
	}
	return body.GenericName(full, args), true
}

// referenceName records how the type's module spells a reference type (a nested type through its outer one, a
// hoisted one by its own name), for the replay's typed nulls and sampled objects. A Java Object is R23's Any, or D's
// Object in R11's equals(Object).
func referenceName(env *typeEnv, t body.JType, names map[string]string, equals bool) {
	switch {
	case t.Kind != body.Ref || t.IsAny() || t.Name == body.Unknown:
		return
	case t.Name == "java.lang.Object" && equals:
		names[t.Name] = "Object"
		return
	case t.Name == "java.lang.Object":
		names[t.Name] = "Any"
		return
	}
	if d, err := env.D(t); err == nil {
		names[t.Name] = d
	}
}

// paramNames are the D spellings of a member's reference parameter types.
func paramNames(ctx *context, s *sibling) map[string]string {
	names := map[string]string{}
	env := &typeEnv{u: ctx.u, ctx: ctx}
	equals := s.method != nil && Signature(s.method) == "equals(Object)"
	for _, t := range s.params {
		referenceName(env, t, names, equals)
	}
	return names
}

// objectSamples gives each reference parameter type the oracle can build one non-null sample beside null: a public
// constructor of the class whose parameters are all primitives or Strings, declared by its D port (a mapped row that
// keeps Java's signature, or the batch's own), on a class D doesn't declare abstract. A Java Object parameter that is
// R23's Any also gets a String. Types it can't build keep null alone (porter-plan gate (c); P3).
//
// A D value type (a struct or enum: Locale, Currency, RoundingMode) has no null, so a null sample would make Java
// throw NullPointerException where D has a value (Locale's converts to ROOT). It is sampled with its own constants
// that its D port declares and the static factory calls its port plan lists under "oracleSamples", never null; it
// returns why not when a value type has no sample.
func (p *Porter) objectSamples(info *oracleInfo, types []body.JType) string {
	env := &typeEnv{u: p.U}
	for _, t := range types {
		if t.Kind != body.Ref || info.names[t.Name] == "" {
			continue
		}
		var samples []body.Value
		switch {
		case info.names[t.Name] == "Any":
			samples = []body.Value{body.Samples(body.TString)[2]}
		case strings.Contains(t.Name, "<"):
			samples = body.InterfaceSamples(t.Name) // oracle.json "interfaces", beside null
		case env.ValueType(t.Name):
			if info.values == nil {
				info.values = map[string]bool{}
			}
			info.values[t.Name] = true
			samples = p.valueSamples(t.Name)
			if len(samples) == 0 {
				return "a parameter of the D value type " + t.Name + " with neither constants nor oracleSamples"
			}
		default:
			n, ok := p.buildable(t.Name)
			if !ok {
				continue
			}
			samples = []body.Value{n.Value()}
		}
		key := t.Name
		literals := map[string][]body.Value{}
		for k, v := range info.literals {
			literals[k] = v
		}
		for _, sample := range samples {
			have := false
			for _, v := range literals[key] {
				have = have || v == sample
			}
			if !have {
				literals[key] = append(append([]body.Value{}, literals[key]...), sample)
			}
		}
		info.literals = literals
	}
	return ""
}

// markValues records which of a body's reference parameter types (its receiver constructor's included) are D value
// types, as objectSamples does, for a replay written from a committed golden.
func (p *Porter) markValues(info *oracleInfo) {
	env := &typeEnv{u: p.U}
	types := info.params
	if info.maker != nil {
		types = append(append([]body.JType{}, info.maker.params...), info.params...)
	}
	for _, t := range types {
		if t.Kind == body.Ref && !t.IsAny() && t.Name != "java.lang.Object" && env.ValueType(t.Name) {
			if info.values == nil {
				info.values = map[string]bool{}
			}
			info.values[t.Name] = true
		}
	}
}

// valueSamples are a D value type's oracle samples: its public static final constants of its own type (Java enum
// constants included) whose rows map them under their own name, then its port plan's "oracleSamples" calls whose
// factory method its D port declares.
func (p *Porter) valueSamples(typeID string) []body.Value {
	entry, ok := p.U.Types[typeID]
	if !ok {
		return nil
	}
	self := lastPart(typeID)
	var out []body.Value
	mapped := func(element string) *Row {
		row := p.U.Rows[element] // the universe keeps type rows; a member's row comes from its repo's mapping
		if row == nil {
			row = p.U.Row(entry.Project, entry.Tag, element)
		}
		if row == nil || (row.Status != "ported" && row.Status != "adapted") {
			return nil
		}
		return row
	}
	for _, m := range entry.T.Members {
		constant := m.Kind == "constant" ||
			m.Kind == "field" && has(m.Modifiers, "static") && has(m.Modifiers, "final") && str(m.Type) == self
		if !constant || (m.Kind == "field" && str(m.Visibility) != "public") {
			continue
		}
		row := mapped(typeID + "#" + m.Name)
		if row == nil || lastPart(row.DName()) != DName(m.Name) {
			continue
		}
		out = append(out, body.StaticValue(typeID, m.Name))
	}
	if plan := p.U.Plans[typeID]; plan != nil {
		for _, call := range plan.OracleSamples {
			v := body.CallValue(typeID, call)
			name, _, _ := strings.Cut(call, "(")
			declared := false
			for _, m := range entry.T.Members {
				if m.Kind == "method" && m.Name == name && has(m.Modifiers, "static") && m.Signature != nil &&
					mapped(typeID+"#"+*m.Signature) != nil {
					declared = true
				}
			}
			if v != "" && declared {
				out = append(out, v)
			}
		}
	}
	return out
}

var abstractDeclRe = regexp.MustCompile(`(?m)^\s*(?:(?:public|private|package|protected|final|static|deprecated)\s+)*abstract\s+(?:(?:public|private|package|protected|final|static|deprecated)\s+)*class\s+(\w+)\b`)

// buildable is the object sample of a class: its public constructor with the fewest parameters, all primitives or
// Strings, that its D port declares.
func (p *Porter) buildable(typeID string) (body.NewValue, bool) {
	entry, ok := p.U.Types[typeID]
	if !ok || entry.T.Kind != "class" || str(entry.T.Visibility) != "public" {
		return body.NewValue{}, false
	}
	row := MappedRow(p.U, typeID)
	b := p.U.Bodies
	if row == nil || row.DName() == "" || b == nil || b.DeclaredKind == nil {
		return body.NewValue{}, false
	}
	symbol := row.DName()
	for _, module := range []string{headPart(symbol), symbol} {
		for _, m := range abstractDeclRe.FindAllStringSubmatch(b.DeclaredKind(module), -1) {
			if m[1] == lastPart(symbol) {
				return body.NewValue{}, false
			}
		}
	}
	var best *body.NewValue
	for _, m := range entry.T.Members {
		if m.Kind != "constructor" || str(m.Visibility) != "public" || m.Signature == nil {
			continue
		}
		// a constructor's row comes from its repo's mapping (the universe's Rows keep only type rows), else from
		// the batch's own derivation
		ctorRow := p.U.Row(entry.Project, entry.Tag, typeID+"#"+*m.Signature)
		if ctorRow == nil {
			ctorRow = b.batchRow(typeID + "#" + *m.Signature)
		}
		if ctorRow == nil || (ctorRow.Status != "ported" && ctorRow.Status != "adapted") {
			continue
		}
		keeps := true
		for _, r := range ctorRow.Rules {
			keeps = keeps && (r == "R1" || r == "R14" || r == "R19")
		}
		n := body.NewValue{Type: typeID}
		for _, param := range m.Parameters {
			fields := strings.Fields(param)
			if len(fields) != 2 {
				keeps = false
				break
			}
			t := body.TString
			if fields[0] != "String" {
				if body.PrimD(fields[0]) == "" {
					keeps = false
					break
				}
				t = body.JType{Kind: body.Prim, Name: fields[0]}
			}
			samples := body.Samples(t)
			n.Params = append(n.Params, t)
			n.Args = append(n.Args, samples[min(1, len(samples)-1)])
		}
		if keeps && (best == nil || len(n.Params) < len(best.Params)) {
			best = &n
		}
	}
	if best == nil {
		return body.NewValue{}, false
	}
	return *best, true
}

// replays is the unittest text Derive appends after a type: one block per generated body with a replay.
func (b *BodyTranslator) replays(ctx *context) string {
	var elements []string
	for el := range ctx.generated {
		elements = append(elements, el)
	}
	for el := range ctx.filled { // the batch's filled bodies: only this type's
		if strings.HasPrefix(el, ctx.typeID+"#") {
			elements = append(elements, el)
		}
	}
	sort.Strings(elements)
	var out strings.Builder
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, el := range elements {
		r := b.replay[el]
		if r == nil {
			continue
		}
		for _, imp := range r.imports {
			ctx.scope.Used.Set(imp[0], imp[1])
		}
		out.WriteString("\n\n" + r.text)
	}
	return out.String()
}

// oracleable is "" when the oracle can sample and compare a body, else why not.
func oracleable(i *oracleInfo) string {
	switch {
	case !i.ctor && !body.Comparable(i.returns):
		return "a result of type " + i.returns.String()
	}
	for _, p := range i.params {
		if p.Kind == body.Void {
			return "a parameter of a type the translator leaves unresolved (a type variable, or a generic type " +
				"oracle.json's interfaces don't list)"
		}
		if !body.Sampleable(p) {
			return "a parameter of type " + p.String()
		}
	}
	return ""
}

func (i *oracleInfo) makerElement() string {
	if i.maker == nil {
		return ""
	}
	return i.maker.element
}

func (i *oracleInfo) observerNames() []string {
	var out []string
	for _, o := range i.observers {
		out = append(out, o.name)
	}
	return out
}

func (p *Porter) goldenPath(root string, i *oracleInfo) string {
	return filepath.Join(root, "api", "port-oracle", i.project+"-"+i.tag, i.typeID+".json")
}

func readGolden(path string) *body.GoldenFile {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	var g body.GoldenFile
	if json.Unmarshal(raw, &g) != nil || g.Schema != body.OracleVersion {
		return nil
	}
	return &g
}

// OracleOptions are the emit's oracle settings.
type OracleOptions struct {
	GoldenRoot string // the checkout (--in-place) or the output directory the goldens are written under
}

// Oracle runs one round over an emit's translated bodies: it refuses those without an oracle, records missing
// goldens, writes replays, and once the replays are in the modules, runs them. It reports whether the emit must be
// derived again (replays added or bodies refused).
func (p *Porter) Oracle(result *EmitResult, scratch string, opts OracleOptions, log func(string)) bool {
	b := p.U.Bodies
	present := map[string]bool{}
	modules := map[string]Place{}
	for place, text := range result.Files {
		for _, s := range translatedSpans(text) {
			present[s.element] = true
		}
		_ = place
	}
	for _, t := range result.Order {
		if item := result.Items[t]; item != nil {
			modules[item.Module] = item.Place
		}
	}
	// bodies lanes wrote by hand in the emitted types: replayed like translated ones, but reported, never refused
	b.mu.Lock()
	for el, info := range b.hand {
		if d := result.DerivedOf(info.typeID); d != nil && !b.handDone[el] {
			present[el] = true
		}
	}
	b.mu.Unlock()
	var elements []string
	for el := range present {
		elements = append(elements, el)
	}
	sort.Strings(elements)
	changed := false
	var need []*oracleInfo
	for _, el := range elements {
		b.mu.Lock()
		info, replayed, passed := b.info[el], b.replay[el] != nil, b.passed[el]
		_, unchecked := b.NoOracle[el]
		b.mu.Unlock()
		if passed || replayed || unchecked {
			continue
		}
		if info == nil {
			changed = b.fail(el, "no oracle: the body was not recorded") || changed
			continue
		}
		if info.noOracle != "" {
			changed = b.fail(el, "no oracle: "+info.noOracle) || changed
			continue
		}
		if info.blocks != "" {
			changed = b.fail(el, "no oracle: "+info.blocks) || changed
			continue
		}
		if why := b.plan(info, result.DerivedOf(info.typeID)); why != "" {
			changed = b.fail(el, "no oracle: "+why) || changed
			continue
		}
		need = append(need, info)
	}
	if len(need) > 0 {
		sampled := need[:0:0]
		for _, info := range need {
			types := append([]body.JType{}, info.params...)
			if info.maker != nil {
				types = append(types, info.maker.params...)
			}
			b.mu.Lock()
			class := b.classes[info.typeID]
			b.mu.Unlock()
			if class != nil {
				for k, v := range class.names {
					if info.names[k] == "" {
						info.names[k] = v
					}
				}
			}
			if why := p.objectSamples(info, types); why != "" {
				b.fail(info.element, "no oracle: "+why)
				continue
			}
			sampled = append(sampled, info)
		}
		need = sampled
		goldens := p.recordGoldens(need, scratch, opts, log)
		for _, info := range need {
			g := goldens[info.element]
			if g == nil {
				continue // refused while recording
			}
			r, err := p.replayOf(info, g)
			if err != nil {
				changed = b.fail(info.element, "no oracle: "+err.Error()) || changed
				continue
			}
			b.mu.Lock()
			b.replay[info.element] = r
			b.mu.Unlock()
			changed = true
		}
		return true
	}
	if changed {
		return true
	}
	// every present body has its replay in the modules: run the ones not yet passed
	byModule := map[string][]string{}
	for _, el := range elements {
		b.mu.Lock()
		info, passed := b.info[el], b.passed[el]
		_, unchecked := b.NoOracle[el]
		b.mu.Unlock()
		if passed || info == nil || unchecked || b.handDoneOf(el) {
			continue
		}
		for _, t := range result.Order {
			if t == info.typeID || strings.HasPrefix(info.typeID, t+".") {
				byModule[result.Items[t].Module] = append(byModule[result.Items[t].Module], el)
			}
		}
	}
	names := make([]string, 0, len(byModule))
	for m := range byModule {
		names = append(names, m)
	}
	sort.Strings(names)
	type job struct{ module, compiler string }
	var jobs []job
	for _, m := range names {
		for _, c := range Compilers {
			jobs = append(jobs, job{m, c})
		}
	}
	outcomes := make([]map[string]string, len(jobs)) // element -> "" (passed) or the failure
	parallel(len(jobs), func(i int) {
		outcomes[i] = p.runReplays(result, scratch, jobs[i].module, jobs[i].compiler, byModule[jobs[i].module])
	})
	verdict := map[string]string{}
	for i, j := range jobs {
		for _, el := range byModule[j.module] {
			failure, ok := outcomes[i][el]
			if !ok {
				failure = "no result"
			}
			if failure != "" && verdict[el] == "" {
				verdict[el] = j.compiler + ": " + failure
			} else if _, seen := verdict[el]; !seen {
				verdict[el] = ""
			}
		}
	}
	for el, failure := range verdict {
		b.mu.Lock()
		if failure == "" {
			b.passed[el] = true
		} else {
			delete(b.replay, el)
		}
		b.mu.Unlock()
		if failure != "" {
			changed = b.fail(el, "oracle: "+failure) || changed
		} else {
			b.mu.Lock()
			if b.hand[el] != nil {
				b.handDone[el] = true
				b.HandReport[el] = "verified"
			}
			b.mu.Unlock()
		}
	}
	return changed
}

// replayTarget is how a body's replay (and its translation-validation record) reaches it, and how it spells the
// reference types its cases sample.
func (p *Porter) replayTarget(info *oracleInfo) body.ReplayTarget {
	b := p.U.Bodies
	names := map[string]string{}
	b.mu.Lock()
	if class := b.classes[info.typeID]; class != nil {
		for k, v := range class.names {
			names[k] = v
		}
	}
	b.mu.Unlock()
	for k, v := range info.names {
		names[k] = v
	}
	target := body.ReplayTarget{Call: info.dClass + "." + info.dMember}
	switch {
	case info.ctor:
		target = body.ReplayTarget{New: info.dClass, Abstract: info.abstract}
		for _, o := range info.observers {
			target.Observers = append(target.Observers, o.dName)
			target.ObserverTypes = append(target.ObserverTypes, o.returns)
		}
	case info.maker != nil:
		target = body.ReplayTarget{Call: info.dMember, New: info.dClass, CtorParams: info.maker.params,
			Abstract: info.abstract}
	case !info.static:
		// a non-virtual call: LDC leaves an abstract class's vtable empty
		target.Call = "self." + lastPart(info.dClass) + "." + info.dMember // qualified by the class's own name
		target.Setup = "    auto storage = new void[__traits(classInstanceSize, " + info.dClass + ")];\n" +
			"    storage[] = __traits(initSymbol, " + info.dClass + ")[];\n" +
			"    auto self = cast(" + info.dClass + ") storage.ptr; // no constructor: the body never reads it\n"
	}
	target.Names, target.Values = names, info.values
	target.Sandbox = info.sandbox != ""
	return target
}

// replayOf is a body's port:oracle unittest from its golden, laid out by dfmt: what --oracle writes beside the type
// and what the gate regenerates (porter-plan gate (d)).
func (p *Porter) replayOf(info *oracleInfo, g *body.Golden) (*replayText, error) {
	b := p.U.Bodies
	target := p.replayTarget(info)
	var imports [][2]string
	exception := func(java string) (string, error) {
		row := MappedRow(p.U, java)
		if row == nil || row.DName() == "" {
			return "", fmt.Errorf("the thrown %s is not mapped", java)
		}
		imports = append(imports, [2]string{lastPart(row.DName()), row.DName()})
		return lastPart(row.DName()), nil
	}
	if _, npe := body.NullStrings(g.Cases, info.params, target.CtorParams); npe {
		b.mu.Lock()
		b.nullR26[info.element] = true
		b.mu.Unlock()
	}
	var text string
	for _, spread := range []bool{false, true} {
		// the compact form first; where dfmt leaves a line over 120 columns, every long case spread into locals
		target.Spread = spread
		imports = nil
		replay, err := body.DReplay(info.element, target, info.params, info.returns, g.Cases, exception)
		if err != nil {
			return nil, err
		}
		if text, err = formatTop(p.U.Root, replay); err != nil {
			return nil, err
		}
		if len(body.LongLines(text)) == 0 {
			break
		}
	}
	if long := body.LongLines(text); len(long) > 0 {
		line := strings.TrimSpace(strings.Split(text, "\n")[long[0]-1])
		return nil, fmt.Errorf("dfmt leaves replay line %d over %d columns (%s)", long[0], body.LineLimit,
			head(line, 70))
	}
	return &replayText{text: text, imports: imports}, nil
}

// ReplayGoldens writes the replays of the given bodies from their committed goldens, without recording or running
// anything: the gate's regeneration of pipeline output. A body whose golden is missing or stale (another Java
// digest, receiver constructor or observers) gets none, so its region no longer regenerates as committed.
func (p *Porter) ReplayGoldens(result *EmitResult, elements []string) {
	b := p.U.Bodies
	for _, el := range elements {
		b.mu.Lock()
		info := b.info[el]
		b.mu.Unlock()
		if info == nil || b.plan(info, result.DerivedOf(info.typeID)) != "" {
			continue
		}
		p.markValues(info)
		g := readGolden(p.goldenPath(p.U.Root, info))
		if g == nil {
			continue
		}
		old := g.Bodies[el]
		if old == nil || old.Source != info.digest || old.Ctor != info.makerElement() ||
			strings.Join(old.Observers, ",") != strings.Join(info.observerNames(), ",") {
			continue
		}
		if r, err := p.replayOf(info, old); err == nil {
			b.mu.Lock()
			b.replay[el] = r
			b.mu.Unlock()
		}
	}
}

// recordGoldens loads each body's golden or records it on Temurin; a body whose recording fails is refused.
func (p *Porter) recordGoldens(need []*oracleInfo, scratch string, opts OracleOptions,
	log func(string)) map[string]*body.Golden {
	b := p.U.Bodies
	out := map[string]*body.Golden{}
	files := map[string]*body.GoldenFile{}
	var record []*oracleInfo
	for _, info := range need {
		path := p.goldenPath(opts.GoldenRoot, info)
		g, ok := files[path]
		if !ok {
			g = readGolden(path)
			if g == nil && opts.GoldenRoot != p.U.Root {
				g = readGolden(p.goldenPath(p.U.Root, info))
			}
			if g == nil {
				g = &body.GoldenFile{Schema: body.OracleVersion, Java: OracleJava, Type: info.typeID,
					Bodies: map[string]*body.Golden{}}
			}
			files[path] = g
		}
		old := g.Bodies[info.element]
		if old != nil {
			info.extra = old.Extra // a lane's own inputs (the golden's "extra") are recorded with the sampled ones
		}
		if old != nil && old.Source == info.digest && old.Ctor == info.makerElement() &&
			strings.Join(old.Observers, ",") == strings.Join(info.observerNames(), ",") && old.HasExtra() &&
			!nullValue(old, info) {
			out[info.element] = old
			continue
		}
		record = append(record, info)
	}
	if len(record) > 0 {
		recorded, why := p.runJava(record, scratch, log)
		for _, info := range record {
			cases := recorded[info.element]
			if cases == nil {
				reason := why[info.element]
				if reason == "" {
					reason = "Temurin did not run the body"
				}
				b.fail(info.element, "no oracle: "+reason)
				continue
			}
			g := &body.Golden{Source: info.digest, Ctor: info.makerElement(), Observers: info.observerNames(),
				Extra: info.extra, Cases: cases}
			files[p.goldenPath(opts.GoldenRoot, info)].Bodies[info.element] = g
			out[info.element] = g
		}
		for path, g := range files {
			if len(g.Bodies) == 0 {
				continue
			}
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				panic(err)
			}
			if err := os.WriteFile(path, g.Marshal(), 0o644); err != nil {
				panic(err)
			}
		}
	}
	return out
}

// nullValue reports whether a golden passes null for a parameter that is a D value type: recorded before value types
// were sampled without null (P4), it is recorded again.
func nullValue(g *body.Golden, info *oracleInfo) bool {
	types := info.params
	if info.maker != nil {
		types = append(append([]body.JType{}, info.maker.params...), info.params...)
	}
	for _, c := range g.Cases {
		in := append(append([]body.Value{}, c.Ctor...), c.Args...)
		for i, v := range in {
			if v == "null" && i < len(types) && types[i].Kind == body.Ref && info.values[types[i].Name] {
				return true
			}
		}
	}
	return false
}

// runJava records the bodies on the pinned Temurin: element -> cases, and element -> why a body has none (it blocks,
// it crashed the JVM, or the driver could not call it).
func (p *Porter) runJava(bodies []*oracleInfo, scratch string, log func(string)) (map[string][]body.Case,
	map[string]string) {
	var calls []body.OracleBody
	opens := map[string]bool{}
	for _, info := range bodies {
		call := body.OracleBody{Element: info.element, Type: info.typeID, Name: info.name, Static: info.static,
			Params: info.params, Returns: info.returns,
			Inputs: append(body.RecordedInputs(info.element, info.params, info.values, info.literals), info.extra...)}
		call.Abstract = info.abstract
		switch {
		case info.ctor:
			call.Name, call.Ctor, call.Observers = "<init>", info.params, info.observerNames()
			if call.Ctor == nil {
				call.Ctor = []body.JType{}
			}
		case info.maker != nil:
			call.Ctor = info.maker.params
			call.SkipUnmade = tables.ReceiverRules().SkipUnmade && (info.abstract || info.maker.arrays())
			if call.Ctor == nil {
				call.Ctor = []body.JType{}
			}
			call.Inputs = append(body.RecordedInputs(info.element, append(append([]body.JType{}, info.maker.params...),
				info.params...), info.values, info.literals), info.extra...)
		}
		calls = append(calls, call)
		if entry, ok := p.U.Types[info.typeID]; ok && entry.T.Module != nil && entry.T.Package != nil {
			opens[*entry.T.Module+"/"+*entry.T.Package] = true
		} else if entry, ok := p.U.Types[headPart(info.typeID)]; ok && entry.T.Module != nil && entry.T.Package != nil {
			opens[*entry.T.Module+"/"+*entry.T.Package] = true
		}
	}
	keys := make([]string, 0, len(opens))
	for k := range opens {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out, why := map[string][]body.Case{}, map[string]string{}
	// A body that touches the file system (body.Sandboxed) runs in a JVM of its own, in a fresh working directory:
	// what one body creates can't change another's outcome, and nothing is left where the porter runs.
	sandboxed := map[string]bool{}
	for _, info := range bodies {
		if info.sandbox != "" {
			sandboxed[info.element] = true
		}
	}
	var shared []body.OracleBody
	for i, c := range calls {
		if !sandboxed[c.Element] {
			shared = append(shared, c)
			continue
		}
		p.javaRuns([]body.OracleBody{c}, keys, filepath.Join(scratch, fmt.Sprintf("oracle-java-sandbox-%d", i)), out,
			why, log)
	}
	p.javaRuns(shared, keys, filepath.Join(scratch, "oracle-java"), out, why, log)
	return out, why
}

// javaRuns records calls on Temurin into out and why, running again without a call that crashed the JVM.
func (p *Porter) javaRuns(calls []body.OracleBody, keys []string, scratch string, out map[string][]body.Case,
	why map[string]string, log func(string)) {
	// A call that crashes the JVM ends the run: the bodies before it keep their cases, it gets no oracle, and the
	// rest run again without it.
	for attempt := 0; len(calls) > 0 && attempt < 8; attempt++ {
		stdout, stderr, err := p.javaOnce(calls, keys, filepath.Join(scratch, fmt.Sprintf("attempt-%d", attempt)))
		done := parseJava(calls, stdout, out, why, log)
		complete := true
		for _, c := range calls {
			complete = complete && (done[c.Element] || why[c.Element] != "")
		}
		if err == nil && complete {
			break
		}
		if err == nil {
			// the JVM ended early without an error (a body exited it, or closed its standard output): the first
			// body without its cases ended it, as a crash does
			err = fmt.Errorf("the JVM stopped early with status 0")
			log(fmt.Sprintf("oracle: Temurin stopped early with status 0: %s", head(stderr, 600)))
		}
		crashed := -1
		for i, c := range calls {
			if !done[c.Element] && why[c.Element] == "" {
				crashed = i
				break
			}
		}
		if crashed < 0 {
			log(fmt.Sprintf("oracle: Temurin failed: %v: %s", err, head(stderr, 1500)))
			break
		}
		why[calls[crashed].Element] = "the JVM exited while running it (" + strings.TrimSpace(head(stderr, 160)) + ")"
		calls = calls[crashed+1:]
	}
	for _, c := range calls {
		if _, ok := out[c.Element]; !ok && why[c.Element] == "" {
			why[c.Element] = "Temurin did not run the body"
		}
	}
}

// javaOnce runs the driver over calls once.
func (p *Porter) javaOnce(calls []body.OracleBody, opens []string, dir string) (*bytes.Buffer, string, error) {
	java := filepath.Join(p.U.Cache, OracleJava, "bin", "java")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	source := filepath.Join(dir, "Driver.java")
	if err := os.WriteFile(source, []byte(body.JavaDriver(calls)), 0o644); err != nil {
		panic(err)
	}
	// the driver runs in a fresh working directory, removed afterwards: the files the bodies create stay in it, the
	// temporary ones (File.createTempFile) included, through java.io.tmpdir and TMPDIR
	work, err := os.MkdirTemp(dir, "cwd-")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(work)
	args := []string{"-Xshare:auto", "-XX:TieredStopAtLevel=1", "-Djava.io.tmpdir=" + work}
	for _, k := range opens {
		args = append(args, "--add-opens", k+"=ALL-UNNAMED")
	}
	args = append(args, source)
	cmd := exec.Command(java, args...)
	cmd.Dir, cmd.Env = work, append(os.Environ(), "TMPDIR="+work)
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err = cmd.Run()
	return &stdout, stderr.String(), err
}

// parseJava reads the driver's lines into out (complete bodies only) and why; it returns the bodies whose run
// finished, with or without cases.
// The Throwables Temurin raises from its own limits (heap, stack) rather than from Java semantics are
// api/compiler/oracle.json's vmLimits: a case that ends in one is not a behaviour to replay.

func parseJava(calls []body.OracleBody, stdout *bytes.Buffer, out map[string][]body.Case, why map[string]string,
	log func(string)) map[string]bool {
	cases := map[string][]body.Case{}
	bad := map[string]bool{}
	seen, skipped := map[string]int{}, map[string]int{}
	scanner := bufio.NewScanner(stdout)
	scanner.Buffer(make([]byte, 1<<20), 1<<28)
	for scanner.Scan() {
		parts := strings.SplitN(scanner.Text(), "\t", 4)
		if len(parts) != 4 {
			continue
		}
		bi, _ := strconv.Atoi(parts[0])
		ci, _ := strconv.Atoi(parts[1])
		if bi < 0 || bi >= len(calls) || ci >= len(calls[bi].Inputs) {
			continue
		}
		el := calls[bi].Element
		seen[el]++
		if ci < 0 {
			log("oracle: Temurin cannot call " + el + ": " + parts[3])
			why[el] = "Temurin cannot call it: " + head(parts[3], 160)
			bad[el] = true
			continue
		}
		if parts[2] == "S" || (parts[2] == "E" && tables.VMLimit(parts[3])) {
			// a sampled object could not be built on Temurin, or the outcome is the JVM's own limit (an
			// OutOfMemoryError for `new int[Integer.MAX_VALUE]`, which D may allocate or abort on): the case is
			// left out
			skipped[el]++
			continue
		}
		if parts[2] == "T" {
			if why[el] == "" {
				why[el] = fmt.Sprintf("a call does not return within %d ms on Temurin (it blocks)",
					body.CallTimeoutMillis())
			}
			bad[el] = true
			continue
		}
		in := calls[bi].Inputs[ci]
		// the object's fields after the body returned (oracle.json "library" effects); "!" when one couldn't be read
		// the value, then the object's fields, the arrays passed in and the statics written (each optional)
		var fields, argsAfter, staticsBefore, statics []body.Value
		var message body.Value
		segments := strings.Split(parts[3], "\t")
		parts[3] = segments[0]
		for _, seg := range segments[1:] {
			switch {
			case strings.HasPrefix(seg, "fields:"):
				f := strings.TrimPrefix(seg, "fields:")
				probes := calls[bi].Fields
				if strings.HasPrefix(parts[3], "obj:") {
					probes = calls[bi].ResultFields // an object result's own (oracle.json "library" objectResults)
				}
				if f != "!" && len(probes) > 0 {
					fields = strings.Split(f, "|")
					if len(fields) != len(probes) {
						fields = nil
					}
				}
			case strings.HasPrefix(seg, "msg:"):
				message = strings.TrimPrefix(seg, "msg:")
			case strings.HasPrefix(seg, "args:"):
				argsAfter = strings.Split(strings.TrimPrefix(seg, "args:"), "|")
				want := len(in) // the method's arguments, after the receiver's constructor's
				if calls[bi].Name != "<init>" && calls[bi].Ctor != nil {
					want -= len(calls[bi].Ctor)
				}
				if len(argsAfter) != want {
					argsAfter = nil
				}
			case strings.HasPrefix(seg, "statics:"):
				before, after, ok := strings.Cut(strings.TrimPrefix(seg, "statics:"), ">")
				n := len(calls[bi].Statics)
				if ok && before != "!" && after != "!" && n > 0 {
					staticsBefore, statics = strings.Split(before, "|"), strings.Split(after, "|")
					if len(staticsBefore) != n || len(statics) != n {
						staticsBefore, statics = nil, nil
					}
				}
			}
		}
		if unimplemented := tables.ReceiverRules().Unimplemented; calls[bi].Abstract && unimplemented != "" &&
			(parts[2] == "E" && parts[3] == unimplemented || strings.Contains(parts[3], "!"+unimplemented)) {
			// the minimal subclass implements nothing: Java threw where D's empty slot would crash
			if why[el] == "" {
				why[el] = "a case calls a method the oracle's minimal subclass leaves abstract (" + unimplemented + ")"
			}
			bad[el] = true
			continue
		}
		if parts[2] == "R" && (parts[3] == "ref" || parts[3] == body.SelfResult && !tables.ReceiverRules().SelfResult ||
			strings.HasPrefix(parts[3], "obj:") && fields == nil) {
			bad[el] = true
			continue
		}
		if calls[bi].Name != "<init>" && calls[bi].Ctor != nil {
			n := len(calls[bi].Ctor)
			c := body.Case{Ctor: in[:n], Args: in[n:], Prepared: calls[bi].Prep != "" && ci >= calls[bi].PrepFrom}
			switch parts[2] {
			case "R":
				v := parts[3]
				c.Result, c.Fields = &v, fields
				c.ArgsAfter = argsAfter
			case "E":
				c.Throws, c.ThrowsMessage = parts[3], message
			default:
				bad[el] = true
				continue
			}
			cases[el] = append(cases[el], c)
			continue
		}
		c := body.Case{Args: in, Fields: fields, ArgsAfter: argsAfter, StaticsBefore: staticsBefore, Statics: statics}
		switch parts[2] {
		case "R":
			v := parts[3]
			if v == "ref" {
				bad[el] = true
				continue
			}
			if obs, ok := strings.CutPrefix(v, "obs:"); ok {
				c.Observed = []body.Value{}
				if obs != "" {
					c.Observed = strings.Split(obs, "|")
				}
				for _, o := range c.Observed {
					if o == "ref" {
						bad[el] = true
					}
				}
				break
			}
			c.Result = &v
		case "E":
			c.Throws, c.ThrowsMessage = parts[3], message
		default:
			bad[el] = true
			continue
		}
		cases[el] = append(cases[el], c)
	}
	if err := scanner.Err(); err != nil {
		log("oracle: Temurin's output stopped being read: " + err.Error())
	}
	done := map[string]bool{}
	for _, c := range calls {
		n := seen[c.Element]
		if n >= len(c.Inputs) || bad[c.Element] && why[c.Element] != "" {
			done[c.Element] = true
		}
		if c.SkipUnmade && !bad[c.Element] && len(cases[c.Element]) == 0 && skipped[c.Element] == len(c.Inputs) {
			why[c.Element] = "no sampled receiver is made on Temurin (its constructor throws for every case)"
			done[c.Element] = true
		} else if !bad[c.Element] && len(cases[c.Element])+skipped[c.Element] == len(c.Inputs) {
			out[c.Element] = cases[c.Element]
		} else if done[c.Element] && why[c.Element] == "" {
			why[c.Element] = "Temurin gave a result the oracle can't compare"
		}
	}
	return done
}

func head(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}

func tail(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[len(s)-n:]
}

// runReplays builds a runner that executes the module's `port:oracle` unittests (and no other test) and returns
// element -> "" for a pass or the failure.
func (p *Porter) runReplays(result *EmitResult, scratch, module, compiler string, elements []string) map[string]string {
	out := map[string]string{}
	fail := func(why string) map[string]string {
		for _, el := range elements {
			out[el] = why
		}
		return out
	}
	var item *Item
	for _, t := range result.Order {
		if result.Items[t].Module == module {
			item = result.Items[t]
			break
		}
	}
	if item == nil {
		return fail("module not emitted")
	}
	dir := filepath.Join(scratch, "oracle-d", strings.ReplaceAll(module, ".", "_")+"-"+compiler)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		panic(err)
	}
	runner := `module flint_port_oracle_runner;

import core.runtime : Runtime, UnitTestResult;
static import target = ` + module + `;

shared static this()
{
    Runtime.extendedModuleUnitTester = () => UnitTestResult(0, 0, true, false);
}

void main(string[] args) @system
{
    import core.stdc.stdio : printf;

    // with an argument, only that body's replay runs: the porter isolates a replay that crashes the runner
    static foreach (test; __traits(getUnitTests, target))
    {{
        static foreach (uda; __traits(getAttributes, test))
        {
            static if (is(typeof(uda) == string) && uda.length > 12 && uda[0 .. 12] == "port:oracle ")
            if (args.length < 2 || args[1] == uda[12 .. $])
            {
                try
                {
                    test();
                    printf("PASS\t%.*s\n", cast(int) uda.length - 12, uda.ptr + 12);
                }
                catch (Throwable e)
                {
                    printf("FAIL\t%.*s\t%.*s(%d): %.*s\n", cast(int) uda.length - 12, uda.ptr + 12,
                        cast(int) e.file.length, e.file.ptr, cast(int) e.line, cast(int) e.msg.length, e.msg.ptr);
                }
            }
        }
    }}
}
`
	source := filepath.Join(dir, "runner.d")
	if err := os.WriteFile(source, []byte(runner), 0o644); err != nil {
		panic(err)
	}
	// Unrelated modules the import closure compiles may declare natives the runner never calls (an emitted
	// `native` member is a bare prototype): the link ignores unresolved symbols, and a replay that reaches one
	// crashes and fails.
	args := []string{"-unittest", "-i", "-preview=dip1000", "-L--unresolved-symbols=ignore-all", "-I" + result.Overlay}
	for _, r := range p.Repo.ImportPaths(item.Package) {
		args = append(args, "-I"+r)
	}
	// the package's native code (OpenSSL behind SecureRandom) when local natives are applied, so a replay that builds
	// a real object reaches it; the archives are grouped, so their order doesn't matter
	var need []string // the native versions the replays' gated cases need (oracle.json "natives")
	p.U.Bodies.mu.Lock()
	for _, el := range elements {
		if r := p.U.Bodies.replay[el]; r != nil {
			need = append(need, missingVersions(body.NativeVersions(r.text), need)...)
		}
	}
	p.U.Bodies.mu.Unlock()
	args = append(args, p.Repo.NativeLinkFlags(item.Package, compiler, need)...)
	args = append(args, "-of="+filepath.Join(dir, "runner"), source)
	cmd := exec.Command(compiler, args...)
	cmd.Dir, cmd.Env = dir, CompilerEnv()
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return fail("the runner does not build: " + FirstError(stderr.String()))
	}
	runOnce := func(only ...string) (string, string, error) {
		run := exec.Command(filepath.Join(dir, "runner"), only...)
		// replays that create files (FileWriter(String), B34) create them in the scratch directory, as
		// Temurin's driver does, never in the checkout
		run.Dir = dir
		var stdout, stderr bytes.Buffer
		run.Stdout, run.Stderr = &stdout, &stderr
		err := run.Run()
		return stdout.String(), stderr.String(), err
	}
	read := func(stdout string) {
		for _, line := range strings.Split(stdout, "\n") {
			parts := strings.SplitN(line, "\t", 3)
			switch {
			case len(parts) >= 2 && parts[0] == "PASS":
				out[parts[1]] = ""
			case len(parts) == 3 && parts[0] == "FAIL":
				out[parts[1]] = parts[2]
			}
		}
	}
	stdout, runErr, err := runOnce()
	if err == nil {
		read(stdout)
		return out
	}
	// a replay crashed the runner (a null dereference D can't catch): each body runs alone, so the crash fails only
	// its own
	for _, el := range elements {
		stdout, runErr, err = runOnce(el)
		if err != nil {
			out[el] = "the runner failed: " + tail(runErr, 300)
			continue
		}
		read(stdout)
	}
	return out
}

// invalidate drops the replays that construct their receiver with a refused constructor body: they record again
// with another constructor.
func (b *BodyTranslator) invalidate(ctor string) {
	b.mu.Lock()
	defer b.mu.Unlock()
	for el, info := range b.info {
		if info.maker != nil && info.maker.element == ctor {
			delete(b.replay, el)
			delete(b.passed, el)
		}
	}
}

// fail refuses a translated body (true: the emit derives again) or reports a hand-written one (false: the lane's
// body stays, and the emit fails at the end).
func (b *BodyTranslator) fail(element, reason string) bool {
	b.mu.Lock()
	hand := b.hand[element] != nil
	if hand {
		b.handDone[element] = true
		b.HandReport[element] = reason
		delete(b.replay, element)
	}
	b.mu.Unlock()
	if hand {
		return false
	}
	if why, ok := strings.CutPrefix(reason, "no oracle: "); ok {
		if b.IR != nil && b.IR.adopted(element) && !tables.AdoptsWithoutOracle(why) {
			// --ir-adopt: a body only the IR lowers lands oracle-verified, or with a noOracle reason oracle.json's
			// adoption lists (none yet)
			b.Refuse(element, "IR-only body without an oracle: "+why)
			return true
		}
		// a body the oracle can't sample or compare lands without a replay, like a hand body without one; the
		// report lists it, and its unittests are the lane's (README, "The JDK lane procedure")
		b.mu.Lock()
		b.NoOracle[element] = why
		delete(b.replay, element)
		b.mu.Unlock()
		return false
	}
	b.Refuse(element, reason)
	return true
}

// staticNoOracle is why the oracle can't check a body, as far as its signature and type tell before anything is
// sampled or recorded ("" when they don't stop it): what the gate can check of oracle.json's adoption reasons.
func (b *BodyTranslator) staticNoOracle(element string) string {
	b.mu.Lock()
	defer b.mu.Unlock()
	info := b.info[element]
	switch {
	case info == nil:
		return "the body was not recorded"
	case info.noOracle != "":
		return info.noOracle
	}
	return info.blocks
}

// HandFailures are the hand-written bodies whose oracle failed (not those without one).
func (b *BodyTranslator) HandFailures() []string {
	b.mu.Lock()
	defer b.mu.Unlock()
	var out []string
	for el, r := range b.HandReport {
		if strings.HasPrefix(r, "oracle:") {
			out = append(out, el)
		}
	}
	sort.Strings(out)
	return out
}

func (b *BodyTranslator) handDoneOf(element string) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.handDone[element] && b.HandReport[element] != "verified" && b.replay[element] == nil
}
