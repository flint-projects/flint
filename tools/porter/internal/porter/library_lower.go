// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"flint/tools/porter/internal/tables"
	"regexp"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"
)

// The whole-library compile's bodies (ADR-038): every body, field initializer and initializer block is lowered by the
// FIR body passes with the IR's own declaration facts and libCalls' callee facts. A body that holds a refusal becomes
// a stub; a field whose initializer does is pending, and an instance initializer that does stubs its type's
// constructors. The attributes are then inferred to their greatest fixpoint over the whole library, a stub carrying
// none.

// StubRule is the census rule a stub body carries.
const StubRule = "ADR-038 stub"

// stubHelper is the generated helper a stub calls: it builds Java's UnsupportedOperationException.
func (l *library) stubHelper() string { return l.runtimePrefix() + ".compilerstub" }

// stubBody is a function body that throws the refusal.
func stubBody(why string) *ir.Node {
	return &ir.Node{K: "Block", Kind: "stub", Text: why, Implicit: true}
}

// refusalText is a body's first refusal as the census and the stub spell it: "<form> [<slice> <rule>]: <detail>".
func refusalText(first *ir.Node) (form, text string) {
	ref := ir.RefusalOf(first)
	tag := strings.TrimSpace(ref.Slice + " " + ref.Rule)
	text = ref.Form
	if tag != "" {
		text += " [" + tag + "]"
	}
	if ref.Detail != "" {
		text += ": " + ref.Detail
	}
	return ref.Form, text
}

// lower lowers every body of the declared corpus.
func (l *library) lower() {
	st := l.final
	decls := st.Facts().WithCalls(l.calls)
	var typeDecl func(t *ir.Node)
	typeDecl = func(t *ir.Node) {
		if t.DKind == "" {
			return
		}
		ctorStub := ""
		for i := 0; i < len(t.Members); i++ {
			m := t.Members[i]
			switch m.K {
			case "Type":
				typeDecl(m)
			case "Init":
				if m.Origin == "mandated" {
					continue
				}
				if first := ir.LowerMember(t, m, decls); first != nil {
					_, why := refusalText(first)
					if !hasWord(m.Mods, "static") {
						ctorStub = "instance initializer: " + why
					}
					l.census.initializer(t, why)
					t.Members = append(t.Members[:i], t.Members[i+1:]...)
					i--
				}
			case "Field":
				if m.Init == nil || m.Storage == ir.StorageLazy || m.Storage == ir.StorageConstant {
					continue
				}
				if first := ir.LowerMember(t, m, decls); first != nil {
					_, why := refusalText(first)
					t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element,
						Why: "field initializer: " + why, Sym: m.Sym, By: "compile-library", Implicit: true}
					l.census.pendingField(m.Element, why)
				}
			}
		}
		for _, m := range t.Members {
			if m.K != "Method" || m.Origin == "mandated" || m.Origin == "implicit" || m.Body == nil ||
				m.Body.K != "Block" || m.Body.Kind == "stub" || m.Body.Kind == "lines" {
				continue
			}
			if ctorStub != "" && m.Role == "ctor" {
				l.stub(t, m, ctorStub)
				continue
			}
			if m.Role == "ctor" {
				l.dropObjectSuper(t, m)
			}
			if first := ir.LowerMember(t, m, decls); first != nil {
				_, why := refusalText(first)
				l.noteRefusal(m, why)
				l.stub(t, m, why)
				continue
			}
			if why := l.valueRefusal(t, m); why != "" {
				l.analysis.note("CL42", m.Element)
				l.stub(t, m, why)
				continue
			}
			if why := l.helperShadowed(t, m); why != "" {
				l.analysis.note("CL41", m.Element)
				l.stub(t, m, why)
				continue
			}
			if why := l.bodyRefusal(t, m); why != "" {
				l.analysis.note(why[:4], m.Element)
				l.stub(t, m, why)
				continue
			}
			if why := l.widenedRefusal(m.Body); why != "" {
				l.analysis.note("CL31", m.Element)
				l.stub(t, m, why)
				continue
			}
			if why := l.inferenceRefusal(m.Body); why != "" {
				l.analysis.note("CL27", m.Element)
				l.stub(t, m, why)
				continue
			}
			if m.Role == "ctor" {
				fileLineWords(m)
			}
			l.instanceStatics(t, m)
			if why := l.localClasses(t, m); why != "" {
				l.analysis.note("CL47", m.Element)
				l.stub(t, m, why)
				continue
			}
			l.qualifyDefaults(t, m)
			if why := l.qualifyCopied(t, m); why != "" {
				l.analysis.note("CL26p", m.Element)
				l.stub(t, m, why)
				continue
			}
			l.census.compiled(t, m)
		}
	}
	for _, tm := range l.stubLater {
		l.stub(tm[0], tm[1], "CL2c: the override's return type takes the base's, which its body doesn't return")
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
	l.rootThrowableCtors()
	l.fillInStackTraceCalls()
	l.nullCauseCtors()
	l.objectInstances()
	l.inferAttrs(decls)
	// CL75's refused initializers and CL17's impure lazy statics each stub readers, which may be the other's: repeat
	for round := 0; round < 8; round++ {
		before := len(l.stubs)
		changed := l.checkRuntime(decls)
		l.checkLazy(decls)
		if !changed && len(l.stubs) == before {
			break
		}
	}
	l.runtimeCensus()
	refused, bridged := l.throwableOverrides(decls)
	if len(refused)+len(bridged) > 0 {
		l.census.RootOverrides = &RootOverridesReport{Refused: refused, Bridged: bridged}
		l.inferAttrs(decls)
	}
}

// objectIfFact is the fact key under which a method carries CL55's D condition: the instances in which its body
// compiles, a stub in the others.
const objectIfFact = "compile-library.objectIf"

// objectIfBaseFact is a constructor's CL13 base call in CL55's stub branch: D wants a base constructor call on every
// path when the base has no constructor callable without arguments.
const objectIfBaseFact = "compile-library.objectIfBase"

// objectInstances is CL55 (R23): a body that converts a type variable's value to the root class (an Object member
// through it, a monitor, an Object argument) compiles in the instances whose argument is a compiled class or an
// interface; in one whose argument is a String, an array or a druntime Throwable, which have no D conversion to
// Object_ (R23), the body is the stub, under `static if`. Its attributes are a stub's.
func (l *library) objectInstances() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		for _, m := range t.Members {
			if m.K == "Field" && m.Facts[ir.ErasedFact] != "" {
				l.analysis.note("CL97", m.Element)
			}
			if m.K == "Field" && (strings.HasSuffix(m.DType, "segments.MemorySegment") || m.DType == "MemorySegment") {
				l.analysis.note("CL101", m.Element)
			}
			if m.K != "Method" || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" {
				continue
			}
			l.noteRound11(m)
			if cond := objectCondition(m.Body); cond != "" {
				if m.Facts == nil {
					m.Facts = map[string]string{}
				}
				m.Facts[objectIfFact] = cond
				addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
				l.analysis.note("CL55", m.Element)
			}
		}
	})
}

// noteRound11 counts a lowered body's round-11 forms in the findings: CL98's upcast to an inferred type argument,
// CL99's array of arrays, CL100's formatter-picked check.
func (l *library) noteRound11(m *ir.Node) {
	seen := map[string]bool{}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		rule := ""
		switch {
		case n.K == "DynCast" && n.By == ir.CallsName && n.Type != "Ljava/lang/Object;":
			rule = "CL98"
		case n.K == "NewArray" && (len(n.Dims) > 1 || strings.HasPrefix(n.T, "[[") && len(n.Dims) > 0):
			rule = "CL99"
		case n.K == "DCall" && strings.Contains(n.Callee, "!\""):
			rule = "CL100"
		}
		if rule != "" && !seen[rule] {
			seen[rule] = true
			l.analysis.note(rule, m.Element)
		}
		return true
	})
}

// objectCondition is the D condition under which every conversion of a type variable to the root class in a body
// compiles ("" when it has none).
func objectCondition(b *ir.Node) string {
	seen := map[string]bool{}
	var cs []string
	ir.Walk(b, "", func(_ string, n *ir.Node) bool {
		if n.K == "DCall" && n.Facts[ir.ErasedFact] != "" && strings.HasPrefix(n.T, "T") && strings.HasSuffix(n.T, ";") {
			// CL97: an erased field's read casts the root class (or the bound) back to the variable's instance
			if v := n.T[1 : len(n.T)-1]; !seen[v] {
				seen[v] = true
				cs = append(cs, "is("+v+" : "+n.Facts[ir.ErasedDFact]+") || is("+v+" == interface)")
			}
		}
		if n.K == "DynCast" && n.T == "Ljava/lang/Object;" && n.X != nil {
			x := n.X
			for x.K == "Conv" && x.Implicit && x.X != nil {
				x = x.X
			}
			if strings.HasPrefix(x.T, "T") && strings.HasSuffix(x.T, ";") && n.DType != "" {
				v := x.T[1 : len(x.T)-1]
				if !seen[v] {
					seen[v] = true
					cs = append(cs, "is("+v+" : "+n.DType+") || is("+v+" == interface)")
				}
			}
		}
		return true // a lambda's or local class's body too: the condition covers the declaration in the body
	})
	if len(cs) == 0 {
		return ""
	}
	if len(cs) == 1 {
		return cs[0]
	}
	for i := range cs {
		cs[i] = "(" + cs[i] + ")"
	}
	return strings.Join(cs, " && ")
}

// stub replaces a body by the stub that throws its refusal.
func (l *library) stub(t, m *ir.Node, why string) {
	l.census.stubbed(t, m, why)
	m.Body = stubBody(why)
	m.Attrs = nil
	l.stubs[m] = why
	addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
}

// addImportEntry records a NAME=symbol import on a type, as the calls pass does.
func addImportEntry(t *ir.Node, entry string) {
	for _, have := range t.Imports {
		if have == entry {
			return
		}
	}
	t.Imports = append(t.Imports, entry)
	sortStringsIn(t.Imports)
}

func sortStringsIn(s []string) {
	for i := 1; i < len(s); i++ {
		for j := i; j > 0 && s[j] < s[j-1]; j-- {
			s[j], s[j-1] = s[j-1], s[j]
		}
	}
}

// inferAttrs is attrs (L15) to its greatest fixpoint over the library: every lowered, non-virtual body starts with
// pure, nothrow and @nogc and keeps what its forms and its callees' current attributes allow; a stub has none. A
// declaration's own attributes (R8's `pure nothrow` Throwable constructors) give way to the body's.
func (l *library) inferAttrs(decls ir.Decls) {
	var bodies [][2]*ir.Node
	var typeDecl func(t *ir.Node)
	typeDecl = func(t *ir.Node) {
		if t.DKind == "" {
			return
		}
		for _, m := range t.Members {
			switch {
			case m.K == "Type":
				typeDecl(m)
			case m.K == "Method" && m.Body != nil && m.Body.K == "Block" && m.Body.Kind == "":
				if m.Facts[rootAttrsFact] != "" {
					continue // CL81: the root's attributes, which D gives the override
				}
				if decls.Virtual(t, m) || dVirtual(t, m) || m.Facts[objectIfFact] != "" {
					m.Attrs = nil
					continue
				}
				m.Attrs = []string{"pure", "nothrow", "@nogc"}
				bodies = append(bodies, [2]*ir.Node{t, m})
			}
		}
	}
	for _, u := range l.final.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
	for round := 0; round < 64; round++ {
		changed := false
		for _, b := range bodies {
			attrs := l.newAttrs(b[1], l.implicitSuper(b[0], b[1], ir.BodyAttrs(b[0], b[1], decls)))
			if any, throws := l.runtimeRead(b[1]); any {
				// CL75: the accessor reads shared state and allocates the statics object at the class's first use;
				// it throws what the class's initializer may
				attrs = removeWord(removeWord(attrs, "pure"), "@nogc")
				if throws {
					attrs = removeWord(attrs, "nothrow")
				}
			}
			if snapshot, lazy := l.snapshotRead(b[1]); snapshot || lazy {
				// V4: a static served by a getter (S2's holder, B45's ProcessSlot) is no pure read; B45's allocates
				attrs = removeWord(attrs, "pure")
				if lazy {
					attrs = removeWord(attrs, "@nogc")
				}
			}
			if strings.Join(attrs, " ") != strings.Join(b[1].Attrs, " ") {
				b[1].Attrs = attrs
				changed = true
			}
		}
		if !changed {
			return
		}
	}
}

// ---- callee facts from the compiler's own declarations ----

// libCalls are ir.Calls (and the other-field bridge) from the declared library: a method, constructor or field of any
// declared type of the corpus is called as the compiler declared it; a JDK-internal method only through its engine
// binding; anything else is refused with the reason the census ranks.
type libCalls struct {
	l        *library
	st       *ir.State
	elements map[string]string
	nodes    map[string]*ir.Node // canonical type ID -> its declared node
	index    Index
	texts    map[string]string
}

func newLibCalls(l *library, st *ir.State) *libCalls {
	c := &libCalls{l: l, st: st, elements: ir.SymElements(st.Corpus), nodes: map[string]*ir.Node{},
		texts: map[string]string{}}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		c.nodes[libCanonical(strings.TrimPrefix(t.Sym, "T:"))] = t
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
			if (m.K == "Method" || m.K == "Refused") && m.Element != "" && strings.HasPrefix(m.Sym, "M:") {
				c.elements[m.Sym] = m.Element
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	repo := NewRepo(l.root)
	c.index = repo.ModuleIndex(repo.ImportRoots())
	return c
}

// element is a method symbol's element ID.
func (c *libCalls) element(sym string) string {
	if el, ok := c.elements[sym]; ok {
		return el
	}
	return ir.SpellMethodSym(sym)
}

// splitSym splits an M: symbol into its owner's binary name, its name and its descriptor.
func splitSym(sym string) (owner, name, desc string) {
	s := strings.TrimPrefix(sym, "M:")
	paren := strings.IndexByte(s, '(')
	if paren < 0 {
		return "", "", ""
	}
	dot := strings.LastIndexByte(s[:paren], '.')
	return s[:dot], s[dot+1 : paren], s[paren:]
}

// internal reports a JDK-internal type: the engines' side of ADR-038's boundary.
func internal(typeID string) bool {
	for _, p := range []string{"jdk.", "sun.", "com.sun."} {
		if strings.HasPrefix(typeID, p) {
			return true
		}
	}
	return false
}

// outside is the refusal of a callee or field whose type the compiled library doesn't declare.
func (c *libCalls) outside(typeID, el string) *ir.Refusal {
	lt := c.l.types[typeID]
	switch {
	case internal(typeID):
		return &ir.Refusal{Form: "JDK internal without an engine binding", Detail: el, Slice: "engine"}
	case lt != nil && lt.lang != "":
		return &ir.Refusal{Form: "member of a language type", Detail: el, Slice: "rulebook"}
	case typeID == "java.lang.Object":
		return &ir.Refusal{Form: "member of a language type", Detail: el, Slice: "rulebook"}
	case lt != nil && lt.refused != "":
		return &ir.Refusal{Form: "member of a refused type", Detail: typeID + ": " + lt.refused, Slice: "types"}
	case lt != nil:
		return &ir.Refusal{Form: "member of an undeclared type", Detail: typeID, Slice: "types"}
	}
	return &ir.Refusal{Form: "type outside the compiled library", Detail: typeID, Slice: "scope"}
}

// spelled is a declared type's D spelling from its nearest top-level or hoisted ancestor, and the import it needs
// (R13).
func (c *libCalls) spelled(lt *libType) (string, string) {
	base := lt.base()
	parts := []string{}
	for t := lt; t != base; t = t.outer {
		parts = append([]string{t.dname}, parts...)
	}
	parts = append([]string{base.dname}, parts...)
	return strings.Join(parts, "."), base.dname + "=" + base.d
}

// bound is an engine binding's fact, when the element has a binding that resolves against the tree; desc is the
// called method's JVM descriptor.
func (c *libCalls) bound(owner *ir.Node, el, desc string) (*ir.CalleeFact, *ir.Refusal) {
	b, ok := c.l.u.Bindings[el]
	if !ok {
		return nil, nil
	}
	cast, rb := c.resultCast(owner, b)
	if rb != nil {
		b = rb
	}
	wb, fb := c.fieldPaths(el, b)
	if fb != nil {
		b = fb
	}
	source := func(module string) string {
		if text, ok := c.texts[module]; ok {
			return text
		}
		text := ""
		if places := c.index[module]; len(places) > 0 {
			if t, err := py.ReadTextReplace(places[0].Path); err == nil {
				text = t
			}
		}
		c.texts[module] = text
		return text
	}
	javaType := func(name string) (string, error) { return name, nil }
	r, err := resolveBinding(el, b, source, javaType)
	if err != nil {
		return nil, &ir.Refusal{Form: "engine binding", Detail: err.Error(), Slice: "engine"}
	}
	for _, imp := range r.imports { // CL8: the engine function is public
		if hidden := hiddenIn(source(b.Module), imp[0]); hidden != "" {
			c.l.analysis.note("CL8", el)
			return nil, &ir.Refusal{Form: "engine binding", Detail: "engine binding " + el + ": " + b.Module + "." +
				imp[0] + " is " + hidden + " (CL8)", Slice: "engine"}
		}
	}
	for _, imp := range r.imports { // CL32: the engine function speaks the compiled tree's types
		if hand := c.l.handTypesIn(source(b.Module), imp[0]); hand != "" {
			c.l.analysis.note("CL32", el)
			return nil, &ir.Refusal{Form: "engine binding", Detail: "engine binding " + el + ": " + b.Module + "." +
				imp[0] + " takes or returns the hand-written " + hand + ", not the compiled type (CL32)", Slice: "engine"}
		}
	}
	if _, ret, ok := strings.Cut(desc, ")"); ok && strings.HasPrefix(ret, "[") && r.dReturn != "" &&
		!strings.HasSuffix(r.dReturn, "]") {
		// CL67: Security.getImpl's row answers with the engine's Service where Java returns Object[]; the call
		// site's array use (objs[0]) can't compile against it
		c.l.analysis.note("CL67", el)
		return nil, &ir.Refusal{Form: "engine binding", Detail: "engine binding " + el + ": " + b.Module + " returns " +
			r.dReturn + " where Java returns an array (CL67)", Slice: "engine"}
	}
	f := &ir.CalleeFact{D: r.template, Template: r.template, Static: true, Params: libraryBindingParams(el),
		Attrs: b.Attrs}
	for _, imp := range r.imports {
		f.Imports = append(f.Imports, imp[0]+"="+imp[1])
	}
	if cast != nil {
		// M4: the engine keeps the tree's object as D's Object; the call site casts it back
		f.Template = "(cast(" + cast[0] + ") " + r.template + ")"
		f.D = f.Template
		f.Imports = append(f.Imports, cast[1])
		c.l.analysis.note("CL68", el)
	}
	if len(b.Throws) > 0 {
		// M2: an engine that throws (a row's throws) throws flint:java's hand-written classes or its own; compiled
		// code catches the compiled ones, so the call goes through the tree's boundary, which rethrows the compiled
		// class of the same Java name with the message (a receiver form, `$0.m()`, keeps the engine's throw)
		if name, rest, ok := strings.Cut(r.template, "("); ok && !strings.ContainsAny(name, "$ ") {
			f.Template = "javaBoundary!(" + name + ")(" + rest
			f.D = f.Template
			f.Imports = append(f.Imports, "javaBoundary="+c.l.runtimePrefix()+".boundary.javaBoundary")
			f.Attrs = removeWord(f.Attrs, "nothrow")
			c.l.analysis.note("CL60", el)
		}
	}
	if wb != nil {
		if wb.before >= 0 {
			// close0: the field is -1 before the native closes the old number (fileDescriptorClose), so a closed
			// stream never reaches a recycled descriptor, even when the close throws
			f.Template = strings.Replace(f.Template, "$0."+wb.beforeField,
				"javaExchange($0."+wb.beforeField+", "+wb.beforeValue+")", 1)
			f.Imports = append(f.Imports, "javaExchange="+c.l.runtimePrefix()+".nullcheck.javaExchange")
		}
		if wb.store != "" {
			// the engine's result goes into the receiver's field, as JNI's SetIntField does (open0's descriptor)
			f.Template = "$0." + wb.store + " = " + f.Template
		}
		for i, field := range wb.alsoFields {
			// a second write-back after the call (open0's fd.append from the append flag), skipped when it throws
			f.Template = "javaAlso($0." + field + ", " + wb.alsoValues[i] + ", " + f.Template + ")"
			f.Imports = append(f.Imports, "javaAlso="+c.l.runtimePrefix()+".nullcheck.javaAlso")
		}
		f.D = f.Template
	}
	return f, nil
}

// resultCast is M4: a binding row whose only waiting rule is a result cast to a compiled class ({"cast":
// "java.lang.Thread"}) binds in library mode, its call cast to the class as owner spells it. It returns the class's
// spelling and import, and the row without its wait (nil, nil when the row has no such rule).
func (c *libCalls) resultCast(owner *ir.Node, b *Binding) (*[2]string, *Binding) {
	if len(b.Result) == 0 || b.Waits != bindingResultWaits {
		return nil, nil
	}
	var rule map[string]json.RawMessage
	if json.Unmarshal(b.Result, &rule) != nil {
		return nil, nil
	}
	var java string
	if raw, ok := rule["cast"]; !ok || json.Unmarshal(raw, &java) != nil {
		return nil, nil
	}
	for k := range rule {
		if k != "cast" && k != "note" {
			return nil, nil
		}
	}
	lt := c.l.types[libCanonical(java)]
	if lt == nil || lt.refused != "" || lt.lang != "" || c.nodes[lt.id] == nil || c.nodes[lt.id].DKind != "class" {
		return nil, nil
	}
	d, imp := c.spelledFor(owner, lt)
	copied := *b
	copied.Waits = ""
	return &[2]string{d, imp}, &copied
}

// fieldPaths is the file natives' half of engines-6 (CL71): a row whose arguments read the receiver's fields
// ({"field": "fd.fd"}, JNI's GetIntField) or whose result rule stores into one ({"field": "fd.fd"}, SetIntField)
// binds in library mode, each path walked from the native's class through the compiled fields it names. A field on
// the path that is private to another module prints `package` (Java's natives read it through JNI; the module's
// Java package is the reader's). It returns the result's store path ("" for none) and the row without its wait
// (nil, nil when the row has no such form or a path doesn't resolve).
func (c *libCalls) fieldPaths(el string, b *Binding) (*writeBacks, *Binding) {
	if b.Waits == "" || b.On != nil || b.Receiver != "" {
		return nil, nil
	}
	var paths []string
	for _, raw := range b.Items {
		var item struct {
			Field string `json:"field"`
		}
		if json.Unmarshal(raw, &item) == nil && item.Field != "" {
			paths = append(paths, item.Field)
		}
	}
	wb := &writeBacks{}
	var rule struct {
		Field  string          `json:"field"`
		Value  json.RawMessage `json:"value"`
		Before bool            `json:"before"`
		Also   []struct {
			Field string          `json:"field"`
			Value json.RawMessage `json:"value"`
		} `json:"also"`
		Note string `json:"note"`
	}
	stored := -1 // the path index the result goes into
	if len(b.Result) > 0 {
		dec := json.NewDecoder(strings.NewReader(string(b.Result)))
		dec.DisallowUnknownFields()
		if dec.Decode(&rule) != nil || rule.Field == "" {
			return nil, nil
		}
		value := ""
		if len(rule.Value) > 0 {
			var ok bool
			if value, ok = writeBackValue(rule.Value); !ok {
				return nil, nil
			}
		}
		switch {
		case rule.Before && value != "":
			// close0: the field takes value before the call, which reads its old content (fileDescriptorClose)
			wb.before = len(paths)
			wb.beforeValue = value
		case !rule.Before && value == "":
			stored = len(paths)
		default:
			return nil, nil
		}
		paths = append(paths, rule.Field)
		for _, also := range rule.Also {
			v, ok := writeBackValue(also.Value)
			if also.Field == "" || !ok {
				return nil, nil
			}
			wb.alsoValues = append(wb.alsoValues, v)
			paths = append(paths, also.Field)
		}
	}
	if len(paths) == 0 {
		return nil, nil
	}
	if b.Waits != bindingResultWaits && !strings.HasPrefix(b.Waits, `its argument {"field": `) {
		return nil, nil
	}
	typeID, _, _ := strings.Cut(el, "#")
	var spelled []string
	for _, path := range paths {
		d, ok := c.fieldPath(libCanonical(typeID), path)
		if !ok {
			return nil, nil
		}
		spelled = append(spelled, d)
	}
	copied := *b
	copied.Waits = ""
	reads := len(paths) - len(wb.alsoValues)
	if len(b.Result) > 0 {
		reads-- // the rule's own path
	}
	for i := 0; i < reads; i++ {
		read := "$0." + spelled[i]
		if head, _, ok := strings.Cut(spelled[i], "."); ok && !strings.Contains(spelled[i][len(head)+1:], ".") {
			// JNI's GET_FD: a null descriptor object reads as -1, which the engine reports as "Stream Closed"
			read = "($0." + head + " is null ? -1 : $0." + spelled[i] + ")"
		}
		copied.Args = strings.ReplaceAll(copied.Args, "$0."+paths[i], read)
	}
	if wb.before >= 0 && len(b.Result) > 0 && rule.Before {
		wb.beforeField = spelled[wb.before]
		if !strings.Contains(copied.Args, "$0."+spelled[wb.before]) {
			return nil, nil // the field written before the call is the one the call reads
		}
	} else {
		wb.before = -1
	}
	if stored >= 0 {
		wb.store = spelled[stored]
	}
	for i := range wb.alsoValues {
		wb.alsoFields = append(wb.alsoFields, spelled[len(spelled)-len(wb.alsoValues)+i])
	}
	c.l.analysis.note("CL71", el)
	return wb, &copied
}

// writeBacks are a binding's stores into the receiver's fields (CL71): the result into store, a value into
// beforeField before the call (which reads its old content), and each also-field's value after the call.
type writeBacks struct {
	store                    string
	before                   int
	beforeField, beforeValue string
	alsoFields, alsoValues   []string
}

// writeBackValue is a write-back's value as D text: an integer or boolean literal, or a $N placeholder.
func writeBackValue(raw json.RawMessage) (string, bool) {
	var v any
	if json.Unmarshal(raw, &v) != nil {
		return "", false
	}
	switch x := v.(type) {
	case float64:
		if x != float64(int64(x)) {
			return "", false
		}
		return strconv.FormatInt(int64(x), 10), true
	case bool:
		return strconv.FormatBool(x), true
	case string:
		if bindingPlaceholderRe.MatchString(x) {
			return x, true
		}
	}
	return "", false
}

// fieldPath walks a dotted Java field path from a declared class through its fields' compiled types (supertypes
// included), widening a private field of another module to `package`, and returns the path's D spelling.
func (c *libCalls) fieldPath(typeID, path string) (string, bool) {
	start := c.l.types[typeID]
	if start == nil {
		return "", false
	}
	at := start
	var out []string
	for _, name := range strings.Split(path, ".") {
		var field *ir.Node
		var owner *libType
		for t := at; t != nil && field == nil; t = c.l.typeOfSig(t.node.Super) {
			if n := c.nodes[t.id]; n != nil {
				for _, m := range n.Members {
					if m.K == "Field" && m.Name == name && !hasWord(m.Mods, "static") {
						field, owner = m, t
						break
					}
				}
			}
		}
		if field == nil {
			return "", false
		}
		if owner.top().module != start.top().module && hasWord(field.DMods, "private") {
			field.DMods = append(removeWord(field.DMods, "private"), "package")
		}
		out = append(out, dNameOf(field))
		if next := c.l.typeOfSig(field.Type); next != nil {
			at = next
		} else {
			at = nil
		}
	}
	return strings.Join(out, "."), true
}

// member finds a method or constructor node of a declared type by symbol.
func (c *libCalls) member(typeID, sym string) (*libType, *ir.Node, *ir.Node) {
	lt := c.l.types[typeID]
	t := c.nodes[typeID]
	if lt == nil || t == nil {
		return lt, t, nil
	}
	for _, m := range t.Members {
		if (m.K == "Method" || m.K == "Refused") && m.Sym == sym {
			return lt, t, m
		}
	}
	return lt, t, nil
}

// params are a declared function's parameters as the calls pass checks arguments against them: a type variable
// stays the template's own (B43), anything else its erasure; R8's file and line are not Java's.
func params(m *ir.Node) []string {
	var out []string
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue
		}
		if strings.HasPrefix(p.Type, "T") {
			out = append(out, p.Type)
			continue
		}
		out = append(out, ir.Erase(p.Type, nil))
	}
	return out
}

// rootDeclares reports whether sym is a method the compiled root class declares (ADR-038 decision 2, CL50): a call
// javac resolved to java.lang.Object's own equals, hashCode or toString is a call of Object_'s member, whose overlay
// carries R11, never the hand library's engine binding (flint.java.lang.objectmethods speaks D's Object, which a
// String, an array or a type variable's value isn't). Object's other bindings (monitorenter, wait, notify) stay.
func (c *libCalls) rootDeclares(typeID, sym string) bool {
	if typeID != "java.lang.Object" {
		return false
	}
	_, _, m := c.member(typeID, sym)
	return m != nil && m.K == "Method"
}

func (c *libCalls) Callee(owner *ir.Node, sym, recv string) (*ir.CalleeFact, *ir.Refusal) {
	ownerBin, name, desc := splitSym(sym)
	typeID := libCanonical(ownerBin)
	el := c.element(sym)
	if in := tables.Intrinsic(el); in != nil && name != "<init>" {
		// library.json: the compiled tree's own runtime implements it (CL52), throwing the compiled exceptions
		fn := in.Function
		c.l.analysis.note("CL58", el)
		f := &ir.CalleeFact{D: fn, Static: true, Params: append([]string(nil), in.Params...), Attrs: in.Attrs,
			Imports: []string{fn + "=" + c.l.runtimePrefix() + "." + in.Module + "." + fn}}
		if in.Receiver {
			// an instance member: fn(receiver, args...), the receiver as a binding's $0
			holes := []string{"$0"}
			for i := range in.Params {
				holes = append(holes, "$"+strconv.Itoa(i+1))
			}
			f.Template, f.D, f.Static = fn+"("+strings.Join(holes, ", ")+")", fn+"("+strings.Join(holes, ", ")+")", false
		}
		return f, nil
	}
	if name != "<init>" && !c.rootDeclares(typeID, sym) {
		if f, r := c.bound(owner, el, desc); f != nil || r != nil {
			return f, r
		}
		if rt := strings.TrimSuffix(strings.TrimPrefix(recv, "L"), ";"); recv != "this" && rt != "" &&
			!strings.Contains(rt, "<") {
			if other := libCanonical(strings.ReplaceAll(rt, "/", ".")); other != typeID {
				_, rest, _ := strings.Cut(el, "#")
				if f, r := c.bound(owner, other+"#"+rest, desc); f != nil || r != nil {
					return f, r
				}
			}
		}
	}
	lt, t, m := c.member(typeID, sym)
	if t == nil || t.DKind == "" {
		return nil, c.outside(typeID, el)
	}
	if m == nil {
		if name == "<init>" && desc == "()V" {
			d, imp := c.spelledFor(owner, lt)
			return &ir.CalleeFact{D: d, Imports: []string{imp}}, nil // D's implicit default constructor
		}
		return nil, &ir.Refusal{Form: "undeclared member", Detail: el, Slice: "facts"}
	}
	if m.K == "Refused" {
		form := "calls a pending member"
		if name == "<init>" {
			form = "calls a pending constructor"
		}
		return nil, &ir.Refusal{Form: form, Detail: el + ": " + m.Why, Slice: "facts"}
	}
	f := &ir.CalleeFact{Params: params(m), Static: hasWord(m.Mods, "static"), Varargs: m.Varargs,
		Member: m.Element, Attrs: m.Attrs, Wildcard: wildcards(m)}
	if r := c.packageFrom(owner, lt, m); r != nil {
		return nil, r
	}
	self := strings.TrimPrefix(owner.Sym, "T:") == ownerBin
	switch {
	case name == "<init>":
		d, imp := c.spelledFor(owner, lt)
		f.D, f.Imports, f.Member = d, []string{imp}, ""
	case f.Static && !self && len(t.TypeParams) > 0 && !c.inside(owner, lt):
		// D gives each instance of a template its own statics: Java's one static is named only inside the type
		return nil, &ir.Refusal{Form: "static of a generic type outside it", Detail: el, Slice: "B7", Rule: "R27"}
	case f.Static && !self:
		d, imp := c.spelledFor(owner, lt)
		f.D, f.Imports = d+"."+dNameOf(m), []string{imp}
	default:
		f.D = dNameOf(m)
		if recv == "this" && !self {
			f.Inherited = true
		}
	}
	return f, nil
}

// wildcards are CL91's marks of a member's wildcard-instance parameters (as params counts them).
func wildcards(m *ir.Node) []bool {
	var out []bool
	any := false
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue
		}
		w := ir.WildcardSig(p.Type)
		any = any || w
		out = append(out, w)
	}
	if !any {
		return nil
	}
	return out
}

// packageFrom is CL92 (V9): a member D declares `package` is visible from its own D package only. Java's package
// access is one package, but a cut-over class (C7) lives under flint.java.* while the rest of its Java package stays
// under the tree's prefix, so Integer's call of NumberFormatException's package-private forInputString crosses D
// packages: refused (nil when visible).
func (c *libCalls) packageFrom(owner *ir.Node, lt *libType, m *ir.Node) *ir.Refusal {
	if lt == nil || m == nil || !hasWord(m.DMods, "package") {
		return nil
	}
	self := c.l.types[libCanonical(strings.TrimPrefix(owner.Sym, "T:"))]
	if self == nil || headPart(topModule(self)) == headPart(topModule(lt)) {
		return nil
	}
	c.l.analysis.note("CL92", m.Element)
	return &ir.Refusal{Form: "package member from another D package", Detail: m.Element + " (" + topModule(lt) +
		", a cut-over module, C7)", Slice: "facts"}
}

// topModule is a type's D module: its top-level type's (a member type declares none of its own).
func topModule(lt *libType) string {
	for lt.module == "" && lt.outer != nil {
		lt = lt.outer
	}
	return lt.module
}

func (c *libCalls) Delegation(owner *ir.Node, sym string, self bool, n int) (*ir.CalleeFact, *ir.Refusal) {
	ownerBin, _, desc := splitSym(sym)
	typeID := libCanonical(ownerBin)
	el := c.element(sym)
	ownLT := c.l.types[libCanonical(strings.TrimPrefix(owner.Sym, "T:"))]
	throwable := ownLT != nil && c.l.throwable(ownLT)
	holes := func() []string {
		out := make([]string, n)
		for i := range out {
			out[i] = "$" + strconv.Itoa(i+1)
		}
		return out
	}
	if lt := c.l.types[typeID]; lt != nil && lt.lang != "" || typeID == "java.lang.Object" {
		// druntime's Throwable or Exception (R8: msg, file, line, nextInChain), or Java's Object
		if typeID == "java.lang.Object" {
			return &ir.CalleeFact{}, nil
		}
		f := &ir.CalleeFact{Attrs: []string{"pure", "nothrow", "@nogc"}} // druntime's Exception and Throwable
		switch desc {
		case "()V":
			f.Complete = []string{"null", "file", "line"}
		case "(Ljava/lang/String;)V":
			f.Params, f.Complete = []string{"Ljava/lang/String;"}, []string{"$1", "file", "line"}
		case "(Ljava/lang/String;Ljava/lang/Throwable;)V":
			f.Params = []string{"Ljava/lang/String;", "Ljava/lang/Throwable;"}
			f.Complete = []string{"$1", "file", "line", "$2"}
		case "(Ljava/lang/String;Ljava/lang/Throwable;ZZ)V":
			// cutover-2 item 1: Throwable(message, cause, enableSuppression, writableStackTrace); the root's
			// constructor records enableSuppression (rootThrowableCtors), and its stack trace is druntime's either way
			f.Params = []string{"Ljava/lang/String;", "Ljava/lang/Throwable;", "Z", "Z"}
			f.Complete = []string{"$1", "file", "line", "$2"}
		case "(Ljava/lang/Throwable;)V":
			// Java's Throwable(cause): the message is the cause's toString, null for none (the tree's runtime)
			f.Params = []string{"Ljava/lang/Throwable;"}
			f.Complete = []string{"causeMessage($1)", "file", "line", "$1"}
			f.Imports = []string{"causeMessage=" + c.l.runtimePrefix() + ".throwables.causeMessage"}
			f.Attrs = []string{"pure", "nothrow"}
		default:
			return nil, &ir.Refusal{Form: "super(...) of a druntime Throwable", Detail: el, Slice: "rulebook",
				Rule: "R8"}
		}
		return f, nil
	}
	_, t, m := c.member(typeID, sym)
	if t == nil || t.DKind == "" {
		return nil, c.outside(typeID, el)
	}
	if m == nil {
		if desc == "()V" {
			return &ir.CalleeFact{}, nil
		}
		return nil, &ir.Refusal{Form: "undeclared constructor", Detail: el, Slice: "facts"}
	}
	if m.K == "Refused" {
		return nil, &ir.Refusal{Form: "calls a pending constructor", Detail: el + ": " + m.Why, Slice: "facts"}
	}
	f := &ir.CalleeFact{Params: params(m), Varargs: m.Varargs, Attrs: m.Attrs}
	if throwable && len(f.Params) != len(m.Params) {
		f.Complete = append(holes(), "file", "line")
		if len(f.Params) == 0 {
			// C3, R8's no-argument constructor: the protected (line, file) one, which the template forwards to
			f.Complete = []string{"line", "file"}
		}
	}
	_ = self
	return f, nil
}

// fieldNode finds a field node of a declared type by symbol.
func (c *libCalls) fieldNode(sym string) (*libType, *ir.Node, *ir.Node) {
	rest := strings.TrimPrefix(sym, "F:")
	rest, _, _ = strings.Cut(rest, ":")
	dot := strings.LastIndex(rest, ".")
	typeID := libCanonical(rest[:dot])
	lt, t := c.l.types[typeID], c.nodes[typeID]
	if t == nil {
		return lt, nil, nil
	}
	for _, m := range t.Members {
		if (m.K == "Field" || m.K == "Refused") && m.Sym == sym {
			return lt, t, m
		}
	}
	return lt, t, nil
}

func (c *libCalls) Inherited(owner *ir.Node, sym string) (*ir.FieldFact, *ir.Refusal) {
	lt, t, m := c.fieldNode(sym)
	switch {
	case t == nil || t.DKind == "":
		owner, _, _ := strings.Cut(strings.TrimPrefix(sym, "F:"), ":")
		return nil, c.outside(libCanonical(headPart(owner)), sym)
	case m == nil:
		return nil, &ir.Refusal{Form: "undeclared field", Detail: sym, Slice: "facts"}
	case m.K == "Refused":
		return nil, &ir.Refusal{Form: "pending field", Detail: m.Element + ": " + m.Why, Slice: "facts"}
	case m.Storage == ir.StorageAtomic:
		return nil, &ir.Refusal{Form: "volatile field", Detail: m.Element, Slice: "B4"}
	}
	static := hasWord(m.Mods, "static") || t.JavaKind == "interface"
	f := &ir.FieldFact{DName: dNameOf(m), Final: hasWord(m.Mods, "final"), Static: static}
	if static && len(t.TypeParams) > 0 && t.JavaKind != "interface" {
		// a generic base class's static (B45's snapshot getter): D finds it unqualified through the subclass, where
		// the bare template names no instance (LinkedHashSet reads HashSet's PRESENT)
		return f, nil
	}
	if static {
		d, imp := c.spelledFor(owner, lt)
		f.Callee, f.Imports = d+"."+dNameOf(m), []string{imp}
		f.DName = ""
	}
	return f, nil
}

// OtherField is CL86: an instance field of another compiled class's object (`node.next`, `mc.precision`,
// `val.mag`), read through its D storage as Java reads it (B26's form; nulls places Java's NullPointerException
// check). The field is a plain D field (or R24's private storage), never atomic, pending or static, and D lets the
// reader's module see it: a private one from its own module (Java's private is the top-level type's, which is one D
// module), a package one from its own D package, a protected one from its own module.
func (c *libCalls) OtherField(owner *ir.Node, sym string) (*ir.FieldFact, *ir.Refusal) {
	lt, t, m := c.fieldNode(sym)
	refuse := func(why string) (*ir.FieldFact, *ir.Refusal) {
		return nil, &ir.Refusal{Form: "field of a reference", Detail: symFieldName(sym) + ": " + why, Slice: "B3",
			Rule: "B22"}
	}
	switch {
	case t == nil || t.DKind == "" || lt == nil:
		return refuse("its class isn't compiled")
	case m == nil:
		return refuse("undeclared")
	case m.K == "Refused":
		return nil, &ir.Refusal{Form: "pending field", Detail: m.Element + ": " + m.Why, Slice: "facts"}
	case hasWord(m.Mods, "static") || t.JavaKind == "interface":
		return refuse("a static")
	case m.Storage != ir.StoragePlain && m.Storage != ir.StorageAccessor:
		return refuse("its storage is " + m.Storage)
	}
	self := c.l.types[libCanonical(strings.TrimPrefix(owner.Sym, "T:"))]
	if self == nil {
		return refuse("the reader isn't compiled")
	}
	sameModule := topModule(self) == topModule(lt)
	switch {
	case hasWord(m.DMods, "private"), hasWord(m.DMods, "protected"):
		if !sameModule {
			return refuse("D's " + strings.Join(m.DMods, " ") + " from another module")
		}
	case hasWord(m.DMods, "package"):
		if !sameModule && headPart(topModule(self)) != headPart(topModule(lt)) {
			return refuse("D's package from another package")
		}
	}
	c.l.analysis.note("CL86", m.Element)
	return &ir.FieldFact{DName: dNameOf(m), Final: hasWord(m.Mods, "final"), Erased: m.Facts[ir.ErasedFact]}, nil
}

// symFieldName is a field symbol's Java name (F:a.B.name:T).
func symFieldName(sym string) string {
	rest, _, _ := strings.Cut(strings.TrimPrefix(sym, "F:"), ":")
	return rest[strings.LastIndex(rest, ".")+1:]
}

// Field is the other-field bridge DeclFacts asks first for a field of another type: a static of a declared type is the
// IR's own (DeclFacts spells it), anything else is refused with its reason.
func (c *libCalls) Field(_ *ir.Node, sym string) (*ir.FieldFact, *ir.Refusal) {
	lt, t, m := c.fieldNode(sym)
	if t == nil || t.DKind == "" {
		owner, _, _ := strings.Cut(strings.TrimPrefix(sym, "F:"), ":")
		typeID := libCanonical(headPart(owner))
		return nil, c.outside(typeID, sym)
	}
	_ = lt
	if m == nil {
		return nil, &ir.Refusal{Form: "undeclared field", Detail: sym, Slice: "facts"}
	}
	if m.K == "Refused" {
		return nil, &ir.Refusal{Form: "pending field", Detail: m.Element + ": " + m.Why, Slice: "facts"}
	}
	return nil, &ir.Refusal{Form: "field of another type", Detail: m.Element, Slice: "facts"}
}

// implicitSuper is CL9: a constructor without an explicit this(...) or super(...) calls its base's no-argument
// constructor (D's implicit super()), so it has at most that constructor's attributes; a base outside the library or
// without a declared no-argument constructor gives none.
func (l *library) implicitSuper(t, m *ir.Node, attrs []string) []string {
	if m.Role != "ctor" || t.Super == "" || t.Super == "Ljava/lang/Object;" || len(attrs) == 0 {
		return attrs
	}
	explicit := false
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		explicit = explicit || n.K == "CtorCall"
		return !explicit && n.K != "Type"
	})
	if explicit {
		return attrs
	}
	l.analysis.note("CL9", m.Element)
	var base []string
	if sup := l.typeOfSig(t.Super); sup != nil {
		if bn := l.calls.nodes[sup.id]; bn != nil {
			for _, x := range bn.Members {
				if x.K == "Method" && x.Role == "ctor" && len(params(x)) == 0 && x.Origin != "implicit" {
					base = x.Attrs
				}
			}
		}
	}
	var out []string
	for _, a := range attrs {
		if hasWord(base, a) {
			out = append(out, a)
		}
	}
	return out
}

// hiddenIn reports a D declaration's restricted visibility in a module's text ("" when public).
func hiddenIn(text, name string) string {
	re := goRe(`(?m)^\s*((?:package(?:\([\w.]*\))?|private)\b)[^;{=]*\b` + regexp.QuoteMeta(name) + `\s*\(`)
	if m := re.FindStringSubmatch(text); m != nil {
		return m[1]
	}
	return ""
}

// inside reports whether a type node is lt itself or declared inside it without being hoisted out.
func (c *libCalls) inside(owner *ir.Node, lt *libType) bool {
	for t := c.l.types[libCanonical(strings.TrimPrefix(owner.Sym, "T:"))]; t != nil; t = t.outer {
		if t == lt {
			return true
		}
		if t.hoisted {
			return false
		}
	}
	return false
}

// ctorAttrs are the attributes of the declared constructor of a class type taking n Java arguments (nil: unknown).
func (l *library) ctorAttrs(sig string, n int) ([]string, bool) {
	lt := l.typeOfSig(sig)
	if lt == nil {
		return nil, false
	}
	t := l.calls.nodes[lt.id]
	if t == nil {
		return nil, false
	}
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "ctor" && len(params(m)) == n {
			if m.Origin == "mandated" && l.baseNeedsArgs(t) {
				return nil, true // CL13 replaces javac's default constructor with a stub that calls the base first
			}
			return m.Attrs, true
		}
	}
	return nil, false
}

// baseNeedsArgs reports whether CL13 gives a class's constructors a base constructor call with default values: its
// base is druntime's Throwable, or a compiled class whose declared constructors all need arguments.
func (l *library) baseNeedsArgs(t *ir.Node) bool {
	if t.DKind != "class" || t.Super == "" || t.Super == "Ljava/lang/Object;" {
		return false
	}
	sup := l.typeOfSig(t.Super)
	if sup == nil {
		return false
	}
	if sup.lang != "" && l.throwable(sup) {
		return true
	}
	bn := l.calls.nodes[sup.id]
	if bn == nil || bn.DKind != "class" {
		return false
	}
	declared := false
	for _, m := range bn.Members {
		if m.K != "Method" || m.Role != "ctor" || m.Origin == "mandated" {
			continue
		}
		declared = true
		if m.Origin == "implicit" {
			return false
		}
		callable := true
		for _, p := range m.Params {
			if p.Init == nil {
				callable = false
			}
		}
		if callable {
			return false
		}
	}
	return declared
}

// newAttrs meets a body's attributes with those of the constructors its B18 `throw new NullPointerException(...)`
// (DNew) calls: the whole library compiles that class too, so its constructor is not assumed pure.
func (l *library) newAttrs(m *ir.Node, attrs []string) []string {
	if len(attrs) == 0 {
		return attrs
	}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K == "GetStatic" && l.lazyStatic(n.Sym) {
			// G9 (V4): B45's getter is `nothrow` only (it allocates and publishes once)
			attrs = removeWord(removeWord(attrs, "pure"), "@nogc")
			if l.lazyThrows[n.Sym] {
				attrs = removeWord(attrs, "nothrow") // CL72: its constructor may throw
			}
		}
		if n.K == "DNew" {
			ca, _ := l.ctorAttrs(n.T, len(n.Args))
			var out []string
			for _, a := range attrs {
				if hasWord(ca, a) {
					out = append(out, a)
				}
			}
			attrs = out
		}
		return n.K != "Type"
	})
	return attrs
}

// lazyThrowsFact marks a B45 lazy static whose pure constructor may throw (CL72): its getter isn't nothrow.
const lazyThrowsFact = "compile-library.lazyThrows"

// checkLazy is CL17 (transitive-emit's finding 1): B45's getter computes the initializer in a nested `pure nothrow`
// function, so a lazy static whose constructor isn't inferred pure and nothrow is pending, and every body that reads
// it is a stub. It repeats with the attributes until nothing changes.
func (l *library) checkLazy(decls ir.Decls) {
	for round := 0; round < 16; round++ {
		gone := map[string]string{}
		pendingEnum := map[*ir.Node]bool{}
		marked := false
		eachType(l.final, func(u *ir.Unit, t *ir.Node) {
			for i, m := range t.Members {
				if m.K != "Field" || m.Storage != ir.StorageLazy || m.Init == nil {
					continue
				}
				var ctor *ir.Node
				ir.Walk(m.Init, "", func(_ string, n *ir.Node) bool {
					if n.K == "New" && ctor == nil {
						ctor = n
					}
					return ctor == nil
				})
				ok := false
				if ctor != nil {
					ca, found := l.ctorAttrs(ctor.T, len(ctor.Args))
					ok = found && hasWord(ca, "pure")
					if ok && !hasWord(ca, "nothrow") && !l.lazyThrows[m.Sym] {
						// round 8: a pure constructor that may throw (TimeUnit's division, Locale.Category's
						// checks) still has no effect but its object; the getter throws where Java's class
						// initialization would, at the first read instead of the class's first use
						if m.Facts == nil {
							m.Facts = map[string]string{}
						}
						m.Facts[lazyThrowsFact] = "1"
						if l.lazyThrows == nil {
							l.lazyThrows = map[string]bool{}
						}
						l.lazyThrows[m.Sym] = true
						marked = true
						l.analysis.note("CL72", m.Element)
					}
				}
				if ok {
					continue
				}
				why := "B45: its constructor isn't pure nothrow (CL17)"
				t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element, Why: why, Sym: m.Sym,
					By: "compile-library", Implicit: true}
				gone[m.Sym] = m.Element
				pendingEnum[t] = pendingEnum[t] || t.Facts["compile-library"] == "enum"
				l.analysis.note("CL17", m.Element)
			}
		})
		if marked {
			// the throwing getters' readers lose nothrow: infer again, then check the lazy statics again
			l.inferAttrs(decls)
			if len(gone) == 0 {
				continue
			}
		}
		if len(gone) == 0 {
			return
		}
		eachType(l.final, func(u *ir.Unit, t *ir.Node) {
			for _, m := range t.Members {
				if pendingEnum[t] && m.By == "compile-library" && m.Body != nil && m.Body.Kind == "lines" &&
					(m.Name == "values" || m.Name == "valueOf") {
					// CL53's values() and valueOf(String) list every constant: one pending makes them stubs
					m.Body = stubBody("CL53: an enum constant of " + strings.TrimPrefix(t.Sym, "T:") + " is pending " +
						"(B45: its constructor isn't pure nothrow, CL17)")
					addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
					continue
				}
				if m.K != "Method" || m.Body == nil || m.Body.Kind == "stub" {
					continue
				}
				reads := ""
				ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
					if el, ok := gone[n.Sym]; ok && reads == "" {
						reads = el
					}
					return reads == ""
				})
				if reads != "" {
					l.census.uncompiled(t, m)
					l.stub(t, m, "pending field [facts]: "+reads+": B45: its constructor isn't pure nothrow (CL17)")
				}
			}
		})
		l.inferAttrs(decls)
	}
}

// spelledFor is spelled in the module of the type owner: a simple name that module binds to another symbol is spelled
// through its module, statically imported (CL18).
func (c *libCalls) spelledFor(owner *ir.Node, lt *libType) (string, string) {
	d, imp := c.spelled(lt)
	name, symbol, _ := strings.Cut(imp, "=")
	b, ok := c.st.Inputs.(ir.Binder)
	if owner == nil || !ok || b.Bind(libCanonical(strings.TrimPrefix(owner.Sym, "T:")), name, symbol) {
		return d, imp
	}
	module := headPart(symbol)
	c.l.analysis.note("CL18", module+"."+d)
	return module + "." + d, "#" + module + "=" + module
}

// errorCatch is CL59: a catch of a subclass of java.lang.Error (OutOfMemoryError, StackOverflowError) is no catch D's
// @safe code may write, whose Error is druntime's (R8: its catch skips cleanup); B28 refuses Error and Throwable
// themselves, this their subclasses the library declares.
func (l *library) errorCatch(body *ir.Node) string {
	why := ""
	ir.Walk(body, "", func(_ string, n *ir.Node) bool {
		if why != "" || n.K == "Type" {
			return false
		}
		if n.K == "Try" {
			for _, cc := range n.Catches {
				for _, t := range cc.Types {
					if l.extendsError(l.typeOfSig(t)) {
						why = "CL59: catch of " + t + ", a java.lang.Error (D's @safe code catches only Exception)"
					}
				}
			}
		}
		return why == ""
	})
	return why
}

// extendsError reports whether a library class is java.lang.Error or a subclass.
func (l *library) extendsError(lt *libType) bool {
	for t, n := lt, 0; t != nil && n < 32; n++ {
		if t.id == "java.lang.Error" {
			return true
		}
		t = l.typeOfSig(t.node.Super)
	}
	return false
}

// rootThrowableCtors is R8 (cutover-2 items 1 and 3) in the constructors of CL62's root throwable classes: a druntime
// super(message, file, line, cause) leaves the cause in D's next, which takeCause_ moves to the class's own cause_ (and
// clears, D's next being druntime's collateral chain); Throwable's four-argument form records enableSuppression.
func (l *library) rootThrowableCtors() {
	for t := range l.throwableRoots {
		for _, m := range t.Members {
			if m.K != "Method" || m.Role != "ctor" || m.Body == nil || m.Body.Kind != "" || len(m.Body.Stmts) == 0 {
				continue
			}
			call := m.Body.Stmts[0]
			if call.K != "CtorCall" || call.Kind != "super" || !strings.HasPrefix(call.Sym, "M:") {
				continue
			}
			if base := l.types[libCanonical(memberOwner(call.Sym))]; base == nil || base.lang == "" {
				continue // a compiled base's constructor: the root below it moved the cause already
			}
			var after []*ir.Node
			if strings.Contains(call.Sym, "Ljava/lang/Throwable;") {
				after = append(after, &ir.Node{K: "ExprStmt", Implicit: true, X: &ir.Node{K: "DCall", Callee: "takeCause_",
					T: "V", Implicit: true}})
			}
			if strings.HasSuffix(call.Sym, "(Ljava/lang/String;Ljava/lang/Throwable;ZZ)V") {
				var flag, writable *ir.Node
				java := 0
				for _, p := range m.Params {
					if p.Implicit && (p.Local == "F" || p.Local == "N") {
						continue
					}
					if java == 2 && p.Type == "Z" {
						flag = &ir.Node{K: "Local", Local: p.Local, DName: dNameOf(p), T: "Z", Implicit: true}
					}
					if java == 3 && p.Type == "Z" {
						writable = &ir.Node{K: "Local", Local: p.Local, DName: dNameOf(p), T: "Z", Implicit: true}
					}
					java++
				}
				if flag == nil || writable == nil {
					l.stub(t, m, "R8: Throwable's four-argument constructor called with other than its own parameters")
					continue
				}
				after = append(after, &ir.Node{K: "ExprStmt", Implicit: true, X: &ir.Node{K: "DCall",
					Callee: "setSuppression_", Args: []*ir.Node{flag, writable}, T: "V", Implicit: true}})
			}
			m.Body.Stmts = append(m.Body.Stmts[:1], append(after, m.Body.Stmts[1:]...)...)
		}
	}
}

// nullCauseCtors is R8's (string, typeof(null)) constructor (cutover-2 item 4): Java's new X("msg", null) picks the
// (String, Throwable) constructor, where D finds it and the (string msg, string file, size_t line) one equally good.
// A template taking typeof(null) matches exactly, so D prefers it; it forwards to the cause form.
func (l *library) nullCauseCtors() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if t.DKind != "class" || lt == nil || !l.throwable(lt) {
			return
		}
		for _, m := range t.Members {
			if m.K != "Method" || m.Role != "ctor" {
				continue
			}
			var java []*ir.Node
			fileLine := false
			for _, p := range m.Params {
				if p.Implicit && (p.Local == "F" || p.Local == "N") {
					fileLine = true
					continue
				}
				java = append(java, p)
			}
			if len(java) != 2 || java[0].DType != "string" || java[1].Type != "Ljava/lang/Throwable;" || !fileLine {
				continue
			}
			ctor := &ir.Node{K: "Method", Role: "ctor", Name: "<init>", DMods: append([]string(nil), m.DMods...),
				Implicit: true, By: "compile-library", Element: m.Element + "@null",
				Facts: map[string]string{ir.O4Name: ir.O4Lazy}, // a ()-template: D infers its attributes
				Params: []*ir.Node{{K: "Param", Name: "message", DName: "message", DType: "string", Implicit: true},
					{K: "Param", Name: "cause", DName: "cause", DType: "typeof(null)", Implicit: true}},
				Body: &ir.Node{K: "Block", Kind: "lines", Implicit: true,
					Names: []string{"this(message, cast(Throwable) null, file, line);"}}}
			for _, p := range m.Params {
				if p.Implicit && (p.Local == "F" || p.Local == "N") {
					c := *p
					ctor.Params = append(ctor.Params, &c)
				}
			}
			t.Members = append(t.Members, ctor)
			l.analysis.note("CL63", t.Element)
			return
		}
	})
}
